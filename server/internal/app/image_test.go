package app

import (
	"bytes"
	"image"
	"image/color"
	"image/gif"
	"image/jpeg"
	"image/png"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestOnlyPicturesAreKept(t *testing.T) {
	img := image.NewRGBA(image.Rect(0, 0, 64, 32))
	img.Set(1, 1, color.RGBA{255, 0, 0, 255})
	var asPNG, asJPEG, asGIF bytes.Buffer
	png.Encode(&asPNG, img)
	jpeg.Encode(&asJPEG, img, nil)
	gif.Encode(&asGIF, img, nil)

	for name, data := range map[string][]byte{"png": asPNG.Bytes(), "jpeg": asJPEG.Bytes()} {
		clean, err := cleanImage(data)
		require.NoError(t, err, name)
		decoded, format, err := image.Decode(bytes.NewReader(clean))
		require.NoError(t, err, name)
		assert.Equal(t, "png", format, "%s is kept as a PNG", name)
		assert.Equal(t, image.Pt(64, 32), decoded.Bounds().Size(), name)
	}

	// A PNG with something after its end keeps only its pixels
	clean, err := cleanImage(append(asPNG.Bytes(), []byte("<script>")...))
	require.NoError(t, err)
	assert.NotContains(t, string(clean), "<script>")

	_, err = cleanImage(asGIF.Bytes())
	assert.ErrorIs(t, err, ErrBadImage)
	_, err = cleanImage([]byte("hello"))
	assert.ErrorIs(t, err, ErrBadImage)
	_, err = cleanImage(asPNG.Bytes()[:40])
	assert.ErrorIs(t, err, ErrBadImage, "cut short")
	_, err = cleanImage(make([]byte, MaxImageBytes+1))
	assert.ErrorIs(t, err, ErrLargeImage)

	// A small file that says it is huge is never decoded
	var huge bytes.Buffer
	png.Encode(&huge, image.NewGray(image.Rect(0, 0, 20000, 1)))
	_, err = cleanImage(huge.Bytes())
	assert.ErrorIs(t, err, ErrLargeImage)
}
