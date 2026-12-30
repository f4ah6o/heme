///|
test "base64 encode and decode roundtrip" {
  let raw = @runtime.bytes_of_str("hello world!")
  let enc = @runtime.enc_base64_str(raw, @runtime.Base64Mode::Standard)
  assert_eq(enc, "aGVsbG8gd29ybGQh")
  let dec = @runtime.enc_base64_decode_vec(enc, @runtime.Base64Mode::Standard)
  assert_eq(@runtime.text_from_utf8_lossy(dec), "hello world!")
  let enc_np = @runtime.enc_base64_str(
    @runtime.bytes_of_str("hi"),
    @runtime.Base64Mode::UrlNoPad,
  )
  assert_eq(enc_np, "aGk")
  let dec_np = @runtime.enc_base64_decode_vec(
    enc_np,
    @runtime.Base64Mode::UrlNoPad,
  )
  assert_eq(@runtime.text_from_utf8_lossy(dec_np), "hi")
}

///|
test "deflate_inflate_raw stored and fixed huffman" {
  let stored : Array[Byte] = [
    b'\x01', b'\x05', b'\x00', b'\xfa', b'\xff', b'h', b'e', b'l', b'l', b'o',
  ]
  let out1 = @runtime.deflate_inflate_raw(stored, 1024UL)
  assert_eq(@runtime.text_from_utf8_lossy(out1), "hello")
  let fixed : Array[Byte] = [
    b'\xcb', b'\x48', b'\xcd', b'\xc9', b'\xc9', b'\x07', b'\x00',
  ]
  let out2 = @runtime.deflate_inflate_raw(fixed, 1024UL)
  assert_eq(@runtime.text_from_utf8_lossy(out2), "hello")
}
