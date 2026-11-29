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

/*
 *  Where the framebuffer lands inside the view, in view pixels (origin at the
 *  view's top-left). When the aspect-fit scale is within
 *  METAL_COMPOSITOR_SNAP_TOLERANCE of a whole number k, the image is shown at
 *  exactly k on a whole-pixel origin, so a pixel-aligned mode that is one
 *  pixel short of the screen (1179 / 2 = 589) stays crisp with a 1 px border
 *  instead of sitting half a pixel off. Otherwise it is the plain aspect fit.
 *
 *  target_width/height is what upscale modes should fill: the snapped image
 *  size, or the whole view when not snapped.
 */
#define METAL_COMPOSITOR_SNAP_TOLERANCE 0.01

struct MetalCompositorPresentRect {
	double x;
	double y;
	double width;
	double height;
	int target_width;
	int target_height;
	bool snapped;
};

static inline MetalCompositorPresentRect MetalCompositorFitPresentRect(
	int framebuffer_width,
	int framebuffer_height,
	double view_pixel_width,
	double view_pixel_height)
{
	MetalCompositorPresentRect r;
	int view_w = (int)(view_pixel_width + 0.5);
	int view_h = (int)(view_pixel_height + 0.5);
	r.x = 0.0;
	r.y = 0.0;
	r.width = view_pixel_width;
	r.height = view_pixel_height;
	r.target_width = view_w;
	r.target_height = view_h;
	r.snapped = false;

	if (framebuffer_width <= 0 || framebuffer_height <= 0 ||
	    view_w <= 0 || view_h <= 0) {
		return r;
	}

	double sx = view_pixel_width / (double)framebuffer_width;
	double sy = view_pixel_height / (double)framebuffer_height;
	double s = sx < sy ? sx : sy;

	int k = (int)(s + 0.5);
	if (k >= 1) {
		double diff = s - (double)k;
		if (diff < 0.0) diff = -diff;
		long w = (long)framebuffer_width * k;
		long h = (long)framebuffer_height * k;
		if (diff <= (double)k * METAL_COMPOSITOR_SNAP_TOLERANCE &&
		    w <= view_w && h <= view_h) {
			r.x = (double)((view_w - w) / 2);
			r.y = (double)((view_h - h) / 2);
			r.width = (double)w;
			r.height = (double)h;
			r.target_width = (int)w;
			r.target_height = (int)h;
			r.snapped = true;
			return r;
		}
	}

	r.width = framebuffer_width * s;
	r.height = framebuffer_height * s;
	r.x = (view_pixel_width - r.width) / 2.0;
	r.y = (view_pixel_height - r.height) / 2.0;
	return r;
}

#endif /* METAL_COMPOSITOR_DRAWABLE_POLICY_H */
