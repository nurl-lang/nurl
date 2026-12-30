### Changed

- **The unikernel's drivers, socket layer and block layer are checked code over
  one small file of raw access** (`unikernel/drivers/virtdev.nu`): the device's
  registers, rings and buffers belong to a value that resets the device before
  their memory goes. What is left raw in the socket layer is the ABI's own
  pointers. The benchmark kernels and `pttvoice` hold no raw blocks either.

### Fixed

- **A virtio disk that stops answering is reset before the request fails.** It
  could still write into the caller's buffer after its owner had released it.
- **A sector number whose sum with the count wraps is refused by the virtio-blk
  driver**, and a received frame is read from the buffer its descriptor belongs
  to, not from the address that stands in the ring.
- **`udp_peer_addr` on the unikernel's sockets names memory that stays**: the text
  was freed by the next datagram.
- **pttvoice: a frame shorter than 20 ms is no longer read past its end by
  libopus**, and an error of libopus or ALSA (a negative C `int`) is seen as one.
