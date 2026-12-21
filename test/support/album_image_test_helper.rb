require "zlib"

module AlbumImageTestHelper
  def png_bytes
    chunk = ->(type, data) { [ data.bytesize ].pack("N") + type + data + [ Zlib.crc32(type + data) ].pack("N") }
    "\x89PNG\r\n\x1a\n".b + chunk.call("IHDR", [ 1, 1, 8, 2, 0, 0, 0 ].pack("NNC5")) +
      chunk.call("IDAT", Zlib::Deflate.deflate("\x00\xff\x00\x00".b)) + chunk.call("IEND", "".b)
  end

  def album_upload(content = png_bytes, type = "image/png")
    Rack::Test::UploadedFile.new(StringIO.new(content), type, true, original_filename: "image.png")
  end

  def create_album_image(project, content = png_bytes)
    image = project.album_images.new(title: "Image")
    image.image.attach(io: StringIO.new(content), filename: "image.png", content_type: "image/png")
    image.save!
    image
  end
end
