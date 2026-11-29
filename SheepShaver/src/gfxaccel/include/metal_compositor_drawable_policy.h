/*
 *  metal_compositor_drawable_policy.h - Metal compositor drawable size helpers.
 *
 *  (C) 2026 Sierra Burkhart (sierra760)
 */

#ifndef METAL_COMPOSITOR_DRAWABLE_POLICY_H
#define METAL_COMPOSITOR_DRAWABLE_POLICY_H

struct MetalCompositorDrawableSize {
	int width;
	int height;
};

// Largest xBR output, as a multiple of the framebuffer size.
#define METAL_COMPOSITOR_MAX_UPSCALE 6.0

/*
 *  Without upscaling the drawable is framebuffer-sized and the layer's
 *  min/mag filter scales it to the view. With upscaling (xBR) the drawable is
 *  the aspect-fit of the framebuffer into the view's pixel size, so the shader
 *  writes every screen pixel and the layer shows it about 1:1. Upscaling falls
 *  back to framebuffer size when the view is unknown or not larger.
 */
static inline MetalCompositorDrawableSize MetalCompositorTargetDrawableSize(
	int framebuffer_width,
	int framebuffer_height,
	int view_pixel_width,
	int view_pixel_height,
	bool upscale)
{
	MetalCompositorDrawableSize size;
	size.width = framebuffer_width;
	size.height = framebuffer_height;

	if (!upscale || framebuffer_width <= 0 || framebuffer_height <= 0 ||
	    view_pixel_width <= 0 || view_pixel_height <= 0) {
		return size;
	}

	double sx = (double)view_pixel_width / (double)framebuffer_width;
	double sy = (double)view_pixel_height / (double)framebuffer_height;
	double s = sx < sy ? sx : sy;
	if (s > METAL_COMPOSITOR_MAX_UPSCALE) s = METAL_COMPOSITOR_MAX_UPSCALE;
	if (s <= 1.0) return size;

	size.width = (int)(framebuffer_width * s + 0.5);
	size.height = (int)(framebuffer_height * s + 0.5);
	return size;
}

#endif /* METAL_COMPOSITOR_DRAWABLE_POLICY_H */
