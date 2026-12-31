#!/usr/bin/env python3
"""Makes the FBX files of tests/fixtures (and, with `big N out`, one of N x N
quads for measuring speed). Only for whoever changes the fixtures: the tests
read the files as they are.

  python3 tests/fbx_usd_fixtures.py tests/fixtures
  python3 tests/fbx_usd_fixtures.py big 1000 /tmp/big.fbx

The USD ones, tests/fixtures/usd, are written by hand; flat_08.usdc is main.usda
as OpenUSD flattens it:
  Usd.Stage.Open("main.usda").Flatten().Export("flat_08.usdc")
"""
import array, base64, math, struct, sys, zlib


class A:
    """An array property: kind d f l i, its numbers."""
    def __init__(self, kind, v):
        self.kind, self.v = kind, v


class N:
    """A record: name, properties, records inside."""
    def __init__(self, name, *props, kids=()):
        self.name, self.props, self.kids = name, props, list(kids)


class Raw(bytes):
    pass


class C(str):
    """A bare letter in ASCII, a flag in binary."""


def binary(top, version, pack=True):
    wide = version >= 7500
    out = bytearray(b'Kaydara FBX Binary  \0\x1a\0' + struct.pack('<I', version))

    def prop(p):
        if isinstance(p, A):
            t = {'d': 'd', 'f': 'f', 'l': 'q', 'i': 'i'}[p.kind]
            raw = array.array(t, p.v).tobytes()
            z = zlib.compress(raw) if pack and len(raw) > 128 else None
            return p.kind.encode() + struct.pack('<III', len(p.v), 1 if z else 0, len(z or raw)) + (z or raw)
        if isinstance(p, Raw):
            return b'R' + struct.pack('<I', len(p)) + p
        if isinstance(p, C):
            return b'C' + bytes([ord(p) & 1])
        if isinstance(p, str):
            if '::' in p:
                a, b = p.split('::')
                p = b + '\0\x01' + a
            b = p.encode()
            return b'S' + struct.pack('<I', len(b)) + b
        if isinstance(p, float):
            return b'D' + struct.pack('<d', p)
        return b'L' + struct.pack('<q', p) if abs(p) > 0x7fffffff else b'I' + struct.pack('<i', p)

    def put(n):
        at = len(out)
        props = b''.join(prop(p) for p in n.props)
        name = n.name.encode()
        head = 25 if wide else 13
        out.extend(bytes(head) + name + props)
        if n.kids:
            for k in n.kids:
                put(k)
            out.extend(bytes(head))
        out[at:at + head] = struct.pack('<QQQB' if wide else '<IIIB', len(out), len(n.props), len(props), len(name))
    for n in top:
        put(n)
    out.extend(bytes(25 if wide else 13))
    return bytes(out)


def ascii_(top, version):
    out = ['; FBX %d.%d.0 project file' % (version // 1000, version // 100 % 10)]

    def one(p):
        if isinstance(p, C):
            return str(p)
        if isinstance(p, Raw):
            return '\n "' + base64.b64encode(p).decode() + '"'
        if isinstance(p, str):
            return '"' + p.replace('"', '&quot;') + '"'
        return repr(p) if not isinstance(p, float) else '%.15g' % p

    def put(n, deep):
        t = '\t' * deep
        if n.props and isinstance(n.props[0], A):
            a = n.props[0]
            v = a.v
            if n.name == 'KeyAttrDataFloat':
                v = struct.unpack('<%di' % len(v), struct.pack('<%df' % len(v), *v))
            out.append('%s%s: *%d {\n%s\ta: %s\n%s}' % (t, n.name, len(v), t, ','.join(('%.15g' % x) if isinstance(x, float) else str(x) for x in v), t))
            return
        lead = ', ' if n.name == 'Content' else ''
        line = '%s%s: %s%s' % (t, n.name, lead, ', '.join(one(p) for p in n.props))
        if n.kids or not n.props:
            out.append(line + ' {')
            for k in n.kids:
                put(k, deep + 1)
            out.append(t + '}')
        else:
            out.append(line)
    for n in top:
        put(n, 0)
    return ('\n'.join(out) + '\n').encode()


# ── records ──

def P(name, kind, *v):
    return N('P', name, kind, '', 'A', *v)


def props(*ps):
    return N('Properties70', kids=ps)


def layer(name, by, ref, values, index=None, ix=None, no=0):
    k = [N('Version', 101), N('Name', ''), N('MappingInformationType', by), N('ReferenceInformationType', ref), values]
    if index:
        k.append(N(index, A('i', ix)))
    return N(name, no, kids=k)


TICKS = 46186158000


def curve(id_, times, values, flags, data):
    """data: four numbers a key (slope right, slope left of the next, weights as bits, 0)."""
    return N('AnimationCurve', id_, 'AnimCurve::', '', kids=[
        N('Default', float(values[0])), N('KeyVer', 4009),
        N('KeyTime', A('l', [round(t * TICKS) for t in times])),
        N('KeyValueFloat', A('f', [float(v) for v in values])),
        N('KeyAttrFlags', A('i', flags)), N('KeyAttrDataFloat', A('f', [float(x) for d in data for x in d])),
        N('KeyAttrRefCount', A('i', [1] * len(flags)))])


def weights(right, left):
    """Two weights in ten-thousandths, packed the way FBX packs them."""
    return struct.unpack('<f', struct.pack('<HH', round(right * 10000), round(left * 10000)))[0]


def head(version, unit=1.0, axes=(1, 1, 2, 1, 0, 1)):
    up, ups, fr, frs, co, cos = axes
    return [
        N('FBXHeaderExtension', kids=[N('FBXHeaderVersion', 1003), N('FBXVersion', version), N('Creator', 'model3d fixtures')]),
        N('GlobalSettings', kids=[N('Version', 1000), props(
            P('UpAxis', 'int', up), P('UpAxisSign', 'int', ups), P('FrontAxis', 'int', fr), P('FrontAxisSign', 'int', frs),
            P('CoordAxis', 'int', co), P('CoordAxisSign', 'int', cos), P('UnitScaleFactor', 'double', float(unit)))])]


CUBE = [(x, y, z) for z in (-.5, .5) for y in (-.5, .5) for x in (-.5, .5)]
FACES = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
NORMALS = [(0, 0, -1), (0, 0, 1), (0, -1, 0), (0, 1, 0), (-1, 0, 0), (1, 0, 0)]


def cube(id_, size=100.0, materials=1):
    corners = [i for f in FACES for i in f[:-1] + (-1 - f[-1],)]
    k = [N('GeometryVersion', 124),
         N('Vertices', A('d', [c * size for p in CUBE for c in p])),
         N('PolygonVertexIndex', A('i', corners)),
         layer('LayerElementNormal', 'ByPolygon', 'Direct', N('Normals', A('d', [float(c) for n in NORMALS for c in n]))),
         layer('LayerElementUV', 'ByPolygonVertex', 'IndexToDirect', N('UV', A('d', [0., 0., 1., 0., 1., 1., 0., 1.])), 'UVIndex', [0, 1, 2, 3] * 6),
         layer('LayerElementColor', 'ByVertice', 'IndexToDirect', N('Colors', A('d', [1., 0., 0., 1., 0., 1., 0., .5])), 'ColorIndex', [i & 1 for i in range(8)]),
         layer('LayerElementMaterial', 'ByPolygon' if materials > 1 else 'AllSame', 'IndexToDirect',
               N('Materials', A('i', [i % materials for i in range(6)] if materials > 1 else [0])))]
    return N('Geometry', id_, 'Geometry::cube%d' % id_, 'Mesh', kids=k)


def model(id_, name, kind, *ps):
    return N('Model', id_, 'Model::' + name, kind, kids=[N('Version', 232), props(*ps)])


def OO(a, b):
    return N('C', 'OO', a, b)


def OP(a, b, p):
    return N('C', 'OP', a, b, p)


def v3(name, *v):
    return P(name, name if name.startswith('Lcl') else 'Vector3D', *[float(x) for x in v])


def png(w, h, rgb):
    raw = b''.join(b'\0' + b''.join(bytes(rgb(x, y)) for x in range(w)) for y in range(h))
    def chunk(t, d):
        return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d))
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b'')


def nodes_file(version):
    """The whole chain of a transform, scales handed down three ways, a camera,
    a light, two materials and a picture inside, curves of every kind."""
    pic = png(4, 2, lambda x, y: (255, 0, 0) if y == 0 else (0, 0, 255))
    objects = [
        cube(10, materials=2),
        model(100, 'chain', 'Mesh', v3('Lcl Translation', 100, 200, 300), v3('Lcl Rotation', 10, 20, 30), v3('Lcl Scaling', 1, 2, .5),
              P('RotationActive', 'bool', 1), P('RotationOrder', 'enum', 4), v3('PreRotation', 15, -25, 35), v3('PostRotation', 5, 6, 7),
              v3('RotationOffset', 1, 2, 3), v3('RotationPivot', 10, 20, 30), v3('ScalingOffset', 4, 5, 6), v3('ScalingPivot', -10, 5, 8),
              v3('GeometricTranslation', 0, 50, 0), v3('GeometricRotation', 0, 45, 0), v3('GeometricScaling', 1, 1, 2)),
        model(101, 'plain', 'Null', P('InheritType', 'enum', 1), v3('Lcl Translation', 100, 0, 0), v3('Lcl Rotation', 0, 0, 30)),
        model(102, 'apart', 'Null', P('InheritType', 'enum', 0), v3('Lcl Translation', 0, 100, 0), v3('Lcl Rotation', 0, 0, 30)),
        model(103, 'alone', 'Null', P('InheritType', 'enum', 2), v3('Lcl Translation', 0, 0, 100), v3('Lcl Rotation', 0, 0, 30)),
        model(104, 'mover', 'Null'),
        model(105, 'eye', 'Camera', v3('Lcl Translation', 0, 0, 500), v3('Lcl Rotation', 0, 90, 0)),
        model(106, 'lamp', 'Light', v3('Lcl Translation', 0, 300, 0)),
        N('NodeAttribute', 205, 'NodeAttribute::eye', 'Camera', kids=[props(
            P('FilmWidth', 'double', 1.0), P('FilmHeight', 'double', .5), P('ApertureMode', 'enum', 3), P('FocalLength', 'Number', 12.7),
            P('AspectWidth', 'double', 200.0), P('AspectHeight', 'double', 100.0), P('NearPlane', 'double', 10.0), P('FarPlane', 'double', 5000.0))]),
        N('NodeAttribute', 206, 'NodeAttribute::lamp', 'Light', kids=[props(
            P('LightType', 'enum', 2), P('Color', 'Color', 1.0, .5, .25), P('Intensity', 'Number', 250.0), P('InnerAngle', 'Number', 30.0), P('OuterAngle', 'Number', 60.0))]),
        N('Material', 300, 'Material::paint', '', kids=[N('ShadingModel', 'phong'), props(
            P('DiffuseColor', 'Color', .1, .2, .3), P('DiffuseFactor', 'Number', .5), P('SpecularColor', 'Color', .5, .5, .5), P('SpecularFactor', 'Number', .5),
            P('ShininessExponent', 'Number', 30.0), P('EmissiveColor', 'Color', 1.0, 0.0, 0.0), P('EmissiveFactor', 'Number', .25))]),
        N('Material', 301, 'Material::metal', '', kids=[N('ShadingModel', 'unknown'), props(
            P('Maya|base_color', 'Vector3D', .9, .8, .7), P('Maya|metallic', 'Number', 1.0), P('Maya|roughness', 'Number', .25), P('Maya|use_color_map', 'Number', 1.0))]),
        N('Video', 400, 'Video::pic', 'Clip', kids=[N('Type', 'Clip'), N('RelativeFilename', 'pic.png'), N('Content', Raw(pic))]),
        N('Texture', 401, 'Texture::pic', '', kids=[N('Type', 'TextureVideoClip'), N('RelativeFilename', 'pic.png'), props(v3('Scaling', .5, .5, 1))]),
        N('AnimationStack', 500, 'AnimStack::take', '', kids=[props(P('LocalStart', 'KTime', TICKS), P('LocalStop', 'KTime', 5 * TICKS))]),
        N('AnimationLayer', 501, 'AnimLayer::base', ''),
        N('AnimationCurveNode', 502, 'AnimCurveNode::T', '', kids=[props(P('d|X', 'Number', 0.0), P('d|Y', 'Number', 7.0), P('d|Z', 'Number', 0.0))]),
        N('AnimationCurveNode', 503, 'AnimCurveNode::R', '', kids=[props(P('d|X', 'Number', 0.0), P('d|Y', 'Number', 0.0), P('d|Z', 'Number', 0.0))]),
        N('AnimationCurveNode', 504, 'AnimCurveNode::S', '', kids=[props(P('d|X', 'Number', 1.0), P('d|Y', 'Number', 2.0), P('d|Z', 'Number', .5))]),
        # user tangents with weights, then a straight way, then a step
        curve(510, [1, 2, 3, 5], [0, 100, 50, 80], [8 | 0x400 | 0x3000000, 4, 2, 8 | 0x400],
              [(200, -50, weights(.5, .2), 0), (0, 0, 0, 0), (0, 0, 0, 0), (0, 0, 0, 0)]),
        # slopes the reader works out, clamped and not
        curve(511, [1, 2, 4, 5], [0, 90, 90, 720], [8 | 0x100, 8 | 0x100 | 0x4000, 8 | 0x100, 8 | 0x100], [(0, 0, 0, 0)] * 4),
        curve(512, [1, 5], [1, 3], [4, 4], [(0, 0, 0, 0)] * 2),
    ]
    links = [OO(100, 0), OO(10, 100), OO(300, 100), OO(301, 100), OO(101, 100), OO(102, 100), OO(103, 100), OO(104, 0), OO(105, 0), OO(106, 0),
             OO(205, 105), OO(206, 106), OP(401, 300, 'DiffuseColor'), OO(400, 401), OO(501, 500), OO(502, 501), OO(503, 501), OO(504, 501),
             OP(502, 104, 'Lcl Translation'), OP(503, 104, 'Lcl Rotation'), OP(504, 100, 'Lcl Scaling'), OP(510, 502, 'd|X'), OP(511, 503, 'd|Y'), OP(512, 504, 'd|X')]
    return head(version) + [N('Objects', kids=objects), N('Connections', kids=links)]


def skin_file(version):
    """A box on two bones that bends, with a blend shape; inches, +Z up."""
    pts = [(x, y, z) for z in (0., 1., 2.) for (x, y) in ((-.5, -.5), (.5, -.5), (.5, .5), (-.5, .5))]
    corners = []
    for s in (0, 4):
        for i in range(4):
            j = (i + 1) % 4
            corners += [s + i, s + j, s + 4 + j, -1 - (s + 4 + i)]
    corners += [3, 2, 1, -1, 8, 9, 10, -12]
    eye = [1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1.]
    down = eye[:12] + [0., 0., -1., 1.]
    up = eye[:12] + [0., 0., 1., 1.]

    def cluster(i, idx, w, t, link):
        return N('Deformer', i, 'SubDeformer::', 'Cluster', kids=[N('Version', 100), N('Indexes', A('i', idx)), N('Weights', A('d', w)), N('Transform', A('d', t)), N('TransformLink', A('d', link))])
    objects = [
        N('Geometry', 10, 'Geometry::bar', 'Mesh', kids=[N('GeometryVersion', 124), N('Vertices', A('d', [c for p in pts for c in p])), N('PolygonVertexIndex', A('i', corners)),
          layer('LayerElementSmoothing', 'ByPolygon', 'Direct', N('Smoothing', A('i', [1] * 8 + [0, 0])))]),
        N('Geometry', 11, 'Geometry::wide', 'Shape', kids=[N('Version', 100), N('Indexes', A('i', [8, 9])), N('Vertices', A('d', [-1., 0., 0., 1., 0., 0.]))]),
        model(100, 'bar', 'Mesh'), model(101, 'low', 'LimbNode'), model(102, 'high', 'LimbNode', v3('Lcl Translation', 0, 0, 1)),
        N('Deformer', 200, 'Deformer::', 'Skin', kids=[N('Version', 101)]),
        cluster(201, list(range(8)), [1.] * 4 + [.5] * 4, eye, eye), cluster(202, list(range(4, 12)), [.5] * 4 + [1.] * 4, down, up),
        N('Deformer', 210, 'Deformer::', 'BlendShape', kids=[N('Version', 100)]),
        N('Deformer', 211, 'SubDeformer::wide', 'BlendShapeChannel', kids=[N('Version', 100), N('DeformPercent', 50.0), N('FullWeights', A('d', [100.]))]),
        N('AnimationStack', 500, 'AnimStack::bend', '', kids=[props(P('LocalStart', 'KTime', 0), P('LocalStop', 'KTime', 2 * TICKS))]),
        N('AnimationLayer', 501, 'AnimLayer::base', ''),
        N('AnimationCurveNode', 502, 'AnimCurveNode::R', '', kids=[props(P('d|X', 'Number', 0.0), P('d|Y', 'Number', 0.0), P('d|Z', 'Number', 0.0))]),
        N('AnimationCurveNode', 503, 'AnimCurveNode::DeformPercent', '', kids=[props(P('d|DeformPercent', 'Number', 50.0))]),
        curve(510, [0, 2], [0, 90], [4, 4], [(0, 0, 0, 0)] * 2), curve(511, [0, 2], [0, 100], [4, 4], [(0, 0, 0, 0)] * 2),
    ]
    links = [OO(100, 0), OO(101, 0), OO(102, 101), OO(10, 100), OO(200, 10), OO(201, 200), OO(202, 200), OO(101, 201), OO(102, 202), OO(210, 10), OO(211, 210), OO(11, 211),
             OO(501, 500), OO(502, 501), OO(503, 501), OP(502, 102, 'Lcl Rotation'), OP(503, 211, 'DeformPercent'), OP(510, 502, 'd|X'), OP(511, 503, 'd|DeformPercent')]
    return head(version, unit=2.54, axes=(2, 1, 1, -1, 0, 1)) + [N('Objects', kids=objects), N('Connections', kids=links)]


def big_file(n):
    m = n + 1
    pts = [c for j in range(m) for i in range(m) for c in (i / n * 100, math.sin(i * .05) * math.cos(j * .05) * 5, j / n * 100)]
    ix = [k for j in range(n) for i in range(n) for a in [j * m + i] for k in (a, a + m, a + m + 1, -a - 2)]
    uv = [c for j in range(m) for i in range(m) for c in (i / n, j / n)]
    uvi = [k for j in range(n) for i in range(n) for a in [j * m + i] for k in (a, a + m, a + m + 1, a + 1)]
    nr = [c for k in uvi for c in (0., 1., pts[3 * k + 1] * 1e-3)]
    g = N('Geometry', 10, 'Geometry::big', 'Mesh', kids=[N('GeometryVersion', 124), N('Vertices', A('d', pts)), N('PolygonVertexIndex', A('i', ix)),
          layer('LayerElementNormal', 'ByPolygonVertex', 'Direct', N('Normals', A('d', nr))),
          layer('LayerElementUV', 'ByPolygonVertex', 'IndexToDirect', N('UV', A('d', uv)), 'UVIndex', uvi)])
    return head(7500) + [N('Objects', kids=[g, model(100, 'big', 'Mesh')]), N('Connections', kids=[OO(100, 0), OO(10, 100)])]


def main():
    if sys.argv[1] == 'big':
        f = big_file(int(sys.argv[2]))
        open(sys.argv[3], 'wb').write(ascii_(f, 7500) if sys.argv[3].endswith('_ascii.fbx') else binary(f, 7500))
        return
    d = sys.argv[1]
    for name, make in (('nodes', nodes_file), ('skin', skin_file)):
        open('%s/%s_7400.fbx' % (d, name), 'wb').write(binary(make(7400), 7400))
        open('%s/%s_7700.fbx' % (d, name), 'wb').write(binary(make(7700), 7700, pack=False))
        open('%s/%s_ascii.fbx' % (d, name), 'wb').write(ascii_(make(7500), 7500))


main()
