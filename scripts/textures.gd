class_name Textures
extends RefCounted
## Small tileable noise textures generated at startup.


static func noise(size: int, low: float, high: float, frequency: float, seed_: int) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.seed = seed_
	n.frequency = frequency
	n.fractal_octaves = 4
	var img := n.get_seamless_image(size, size)
	img.convert(Image.FORMAT_L8)
	var bytes := img.get_data()
	for i in bytes.size():
		bytes[i] = int(clampf(lerpf(low, high, bytes[i] / 255.0), 0.0, 1.0) * 255.0)
	img = Image.create_from_data(size, size, false, Image.FORMAT_L8, bytes)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
