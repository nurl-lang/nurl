-- Numbers as text and back, and the borders between the two kinds.
for _, x in ipairs { 1, 1.0, -0.0, 1e15, 1e16, 1e100, 0.1, 1 / 3, 123456789012345678, 2^53, 2^63, -2^63, 1 / 0, -1 / 0,
  math.pi, 5e-324, 1.7976931348623157e308, 100, 1e2, 3 // 2, 3.0 // 2, -7 // 2, -7 % 3, 7 % -3, -7.5 % 2, 7 / 2, 2^2,
  math.maxinteger + 1, math.mininteger, math.maxinteger + 1.0, 0x7fffffffffffffff, 0xffffffffffffffff, 0x1p4, 1e1 } do
  print(x, math.type(x), string.format("%.3f %g %.14g %.17g %.15e %a", x, x, x, x, x, x))
end
for _, s in ipairs { "10", " 10 ", "0x10", "1e1", "0x1.8p1", "1e", "", " ", "1 2", "0x", "inf", "nan", ".5", "5.", "1_0",
  "9223372036854775807", "9223372036854775808", "-9223372036854775808", "0x10000000000000000" } do
  print(("%q"):format(s), tonumber(s), math.type(tonumber(s)))
end
print(1 == 1.0, math.maxinteger < math.huge, math.maxinteger + 0.0 == math.maxinteger, 2^53 == 2^53 + 1)
print("10" + 5, "0x10" * 1, "3" // 1.0, 10 .. 20, pcall(function() return "a" + 1 end))
print(math.tointeger(3.0), math.tointeger(3.5), math.tointeger("8"), 3 | 0, pcall(function() return 3.5 | 0 end))
print(string.format("%5d|%-5d|%05d|%+d|%x|%X|%o|%c|%5s|%-5s|%.2s|%q|%i|%u", 42, 42, 42, 42, 255, 255, 8, 65, "a", "a", "abc", "a\nb\0c", 3, 7))
print(string.format("%q %q %q %q", 1, 1.5, math.mininteger, 1 / 0), #string.format("%99.99f", 1e300))
