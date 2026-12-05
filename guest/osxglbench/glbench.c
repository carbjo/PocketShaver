/*
 *  glbench.c - OpenGL 1.4 conformance checks for the Mac OS X guest's GL bridge
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307  USA
 */

/*
 * Every test draws into its own 32 x 32 cell of one GLUT window, reads the
 * pixels back with glReadPixels and compares them with values worked out by
 * hand. Each result is printed (and flushed) as soon as it is known, so a
 * crash in the middle still leaves the earlier lines in the log.
 *
 * Output lines all start with "GLBENCH " so the host can grep them out of
 * osxguest.log ("write fd 1: ...").
 *
 * Builds with Panther's gcc 3.3 (C89, no glext.h needed) and with a modern
 * clang against macOS's legacy GL 2.1, which is used as the reference.
 *
 * Usage: glbench [-o file] [-k] [test-prefix ...]
 *   -o file  also append the results to a file
 *   -k       keep the window open after the run (press Esc or q to quit)
 *   -l       list the tests and exit
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <math.h>

#ifdef __APPLE__
#include <OpenGL/gl.h>
#include <GLUT/glut.h>
#else
#include <GL/gl.h>
#include <GL/glut.h>
#endif

#if defined(__APPLE__) && (defined(__ppc__) || defined(__POWERPC__))
#define GLBENCH_NSLOOKUP 1
#include <mach-o/dyld.h>
#else
#define GLBENCH_NSLOOKUP 0
#include <dlfcn.h>
#endif

/* ---- enums that a GL 1.3-era gl.h may not have ---- */

#ifndef GL_CLAMP_TO_EDGE
#define GL_CLAMP_TO_EDGE 0x812F
#endif
#ifndef GL_TEXTURE0
#define GL_TEXTURE0 0x84C0
#define GL_TEXTURE1 0x84C1
#endif
#ifndef GL_COMBINE
#define GL_COMBINE 0x8570
#define GL_COMBINE_RGB 0x8571
#define GL_COMBINE_ALPHA 0x8572
#define GL_SOURCE0_RGB 0x8580
#define GL_OPERAND0_RGB 0x8590
#define GL_PREVIOUS 0x8578
#endif
#ifndef GL_CONSTANT_COLOR
#define GL_CONSTANT_COLOR 0x8001
#endif
#ifndef GL_FUNC_ADD
#define GL_FUNC_ADD 0x8006
#define GL_MIN 0x8007
#define GL_MAX 0x8008
#define GL_FUNC_SUBTRACT 0x800A
#define GL_FUNC_REVERSE_SUBTRACT 0x800B
#endif
#ifndef GL_GENERATE_MIPMAP
#define GL_GENERATE_MIPMAP 0x8191
#endif
#ifndef GL_MIRRORED_REPEAT
#define GL_MIRRORED_REPEAT 0x8370
#endif
#ifndef GL_TEXTURE_FILTER_CONTROL
#define GL_TEXTURE_FILTER_CONTROL 0x8500
#endif
#ifndef GL_TEXTURE_LOD_BIAS
#define GL_TEXTURE_LOD_BIAS 0x8501
#endif
#ifndef GL_MAX_TEXTURE_LOD_BIAS
#define GL_MAX_TEXTURE_LOD_BIAS 0x84FD
#endif
#ifndef GL_COLOR_SUM
#define GL_COLOR_SUM 0x8458
#endif
#ifndef GL_FOG_COORDINATE_SOURCE
#define GL_FOG_COORDINATE_SOURCE 0x8450
#define GL_FOG_COORDINATE 0x8451
#define GL_FRAGMENT_DEPTH 0x8452
#endif
#ifndef GL_POINT_SIZE_MIN
#define GL_POINT_SIZE_MIN 0x8126
#define GL_POINT_SIZE_MAX 0x8127
#define GL_POINT_FADE_THRESHOLD_SIZE 0x8128
#define GL_POINT_DISTANCE_ATTENUATION 0x8129
#endif
#ifndef GL_INCR_WRAP
#define GL_INCR_WRAP 0x8507
#define GL_DECR_WRAP 0x8508
#endif
#ifndef GL_DEPTH_TEXTURE_MODE
#define GL_DEPTH_TEXTURE_MODE 0x884B
#endif
#ifndef GL_TEXTURE_COMPARE_MODE
#define GL_TEXTURE_COMPARE_MODE 0x884C
#define GL_TEXTURE_COMPARE_FUNC 0x884D
#define GL_COMPARE_R_TO_TEXTURE 0x884E
#endif
#ifndef GL_TEXTURE_BASE_LEVEL
#define GL_TEXTURE_BASE_LEVEL 0x813C
#define GL_TEXTURE_MAX_LEVEL 0x813D
#endif

/* ---- entry points, looked up at run time ---- */

#ifndef APIENTRY
#define APIENTRY
#endif

typedef void (APIENTRY *PFNACTIVETEXTURE)(GLenum);
typedef void (APIENTRY *PFNMULTITEXCOORD2F)(GLenum, GLfloat, GLfloat);
typedef void (APIENTRY *PFNBLENDFUNCSEPARATE)(GLenum, GLenum, GLenum, GLenum);
typedef void (APIENTRY *PFNBLENDCOLOR)(GLclampf, GLclampf, GLclampf, GLclampf);
typedef void (APIENTRY *PFNBLENDEQUATION)(GLenum);
typedef void (APIENTRY *PFNSECONDARYCOLOR3F)(GLfloat, GLfloat, GLfloat);
typedef void (APIENTRY *PFNFOGCOORDF)(GLfloat);
typedef void (APIENTRY *PFNPOINTPARAMETERF)(GLenum, GLfloat);
typedef void (APIENTRY *PFNPOINTPARAMETERFV)(GLenum, const GLfloat *);
typedef void (APIENTRY *PFNWINDOWPOS2I)(GLint, GLint);
typedef void (APIENTRY *PFNMULTIDRAWARRAYS)(GLenum, const GLint *, const GLsizei *, GLsizei);
typedef void (APIENTRY *PFNMULTIDRAWELEMENTS)(GLenum, const GLsizei *, GLenum, const GLvoid **, GLsizei);

typedef struct Entry {
	const char *core;   /* the GL 1.4 (or 1.3) core name */
	const char *alias;  /* the ARB/EXT name it came from */
	const char *version;
	void *address;      /* core name if exported, else the alias */
	int corefound;
	int aliasfound;
} Entry;

enum {
	E_ACTIVETEXTURE,
	E_MULTITEXCOORD2F,
	E_BLENDFUNCSEPARATE,
	E_BLENDCOLOR,
	E_BLENDEQUATION,
	E_SECONDARYCOLOR3F,
	E_FOGCOORDF,
	E_POINTPARAMETERF,
	E_POINTPARAMETERFV,
	E_WINDOWPOS2I,
	E_MULTIDRAWARRAYS,
	E_MULTIDRAWELEMENTS,
	E_COUNT
};

static Entry entries[E_COUNT] = {
	{ "glActiveTexture", "glActiveTextureARB", "1.3" },
	{ "glMultiTexCoord2f", "glMultiTexCoord2fARB", "1.3" },
	{ "glBlendFuncSeparate", "glBlendFuncSeparateEXT", "1.4" },
	{ "glBlendColor", "glBlendColorEXT", "1.4" },
	{ "glBlendEquation", "glBlendEquationEXT", "1.4" },
	{ "glSecondaryColor3f", "glSecondaryColor3fEXT", "1.4" },
	{ "glFogCoordf", "glFogCoordfEXT", "1.4" },
	{ "glPointParameterf", "glPointParameterfARB", "1.4" },
	{ "glPointParameterfv", "glPointParameterfvARB", "1.4" },
	{ "glWindowPos2i", "glWindowPos2iARB", "1.4" },
	{ "glMultiDrawArrays", "glMultiDrawArraysEXT", "1.4" },
	{ "glMultiDrawElements", "glMultiDrawElementsEXT", "1.4" }
};

#define FN(type, index) ((type)entries[index].address)

static void *LookupSymbol(const char *name)
{
#if GLBENCH_NSLOOKUP
	char mangled[128];
	NSSymbol symbol;
	sprintf(mangled, "_%s", name);
	if (!NSIsSymbolNameDefined(mangled))
		return NULL;
	symbol = NSLookupAndBindSymbol(mangled);
	return symbol ? NSAddressOfSymbol(symbol) : NULL;
#else
	static void *library;
	if (!library)
		library = dlopen("/System/Library/Frameworks/OpenGL.framework/Versions/A/OpenGL", RTLD_LAZY);
	return library ? dlsym(library, name) : NULL;
#endif
}

static void LookupEntries(void)
{
	int index;
	void *core;
	void *alias;
	for (index = 0; index < E_COUNT; index++) {
		core = LookupSymbol(entries[index].core);
		alias = LookupSymbol(entries[index].alias);
		entries[index].corefound = core != NULL;
		entries[index].aliasfound = alias != NULL;
		entries[index].address = core ? core : alias;
	}
}

/* ---- results ---- */

#define WIDTH 512
#define HEIGHT 384
#define CELL 32
#define COLUMNS (WIDTH / CELL)

static FILE *outfile;
static int passes;
static int failures;
static int skips;
static int cellindex;
static int cellx;
static int celly;
static GLint alphabits;
static GLint stencilbits;
static GLint depthbits;
static int keepwindow;
static char **filters;
static int filtercount;
static int listonly;
static char failtext[512];
static int failextra;

/* The emulator logs each guest write() of up to 159 characters, so long lines go to
   stdout as several writes: the first part, then "GLBENCH + " continuation lines. */
#define OUTCHUNK 120

static void Out(const char *format, ...)
{
	va_list args;
	char line[1024];
	char chunk[OUTCHUNK + 16];
	size_t length;
	size_t offset;
	size_t part;
	va_start(args, format);
	vsprintf(line, format, args);
	va_end(args);
	if (outfile) {
		fputs(line, outfile);
		fflush(outfile);
	}
	length = strlen(line);
	if (length && line[length - 1] == '\n')
		line[--length] = 0;
	for (offset = 0; offset == 0 || offset < length; offset += part) {
		part = length - offset > OUTCHUNK ? OUTCHUNK : length - offset;
		sprintf(chunk, "%s%.*s\n", offset ? "GLBENCH + " : "", (int)part, line + offset);
		fputs(chunk, stdout);
		fflush(stdout);
		if (!part)
			break;
	}
}

/* Records a mismatch; the first one per test is what gets printed. */
static void Fail(const char *format, ...)
{
	va_list args;
	if (failtext[0]) {
		failextra++;
		return;
	}
	va_start(args, format);
	vsprintf(failtext, format, args);
	va_end(args);
}

static const char *ErrorName(GLenum error)
{
	switch (error) {
	case GL_INVALID_ENUM: return "GL_INVALID_ENUM";
	case GL_INVALID_VALUE: return "GL_INVALID_VALUE";
	case GL_INVALID_OPERATION: return "GL_INVALID_OPERATION";
	case GL_STACK_OVERFLOW: return "GL_STACK_OVERFLOW";
	case GL_STACK_UNDERFLOW: return "GL_STACK_UNDERFLOW";
	case GL_OUT_OF_MEMORY: return "GL_OUT_OF_MEMORY";
	}
	return "unknown error";
}

static void CheckError(const char *where)
{
	GLenum error;
	error = glGetError();
	if (error != GL_NO_ERROR)
		Fail("%s raised %s (0x%04x)", where, ErrorName(error), (unsigned)error);
	while (glGetError() != GL_NO_ERROR)
		;
}

static void ReadPixel(int x, int y, GLubyte *rgba)
{
	glReadPixels(cellx + x, celly + y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
}

/* Compares one pixel of the current cell with r, g, b (and a when a >= 0), 0-255. */
static void ExpectPixel(const char *what, int x, int y, int r, int g, int b, int a, int tolerance)
{
	GLubyte rgba[4];
	ReadPixel(x, y, rgba);
	if (abs(rgba[0] - r) > tolerance || abs(rgba[1] - g) > tolerance || abs(rgba[2] - b) > tolerance ||
		(a >= 0 && abs(rgba[3] - a) > tolerance)) {
		if (a >= 0)
			Fail("%s at (%d,%d): got %d,%d,%d,%d, expected %d,%d,%d,%d", what, x, y,
				rgba[0], rgba[1], rgba[2], rgba[3], r, g, b, a);
		else
			Fail("%s at (%d,%d): got %d,%d,%d, expected %d,%d,%d", what, x, y,
				rgba[0], rgba[1], rgba[2], r, g, b);
	}
}

/* Number of pixels in a size x size box at (x, y) of the cell whose red channel is over 127. */
static int CountLit(int x, int y, int size)
{
	GLubyte pixels[CELL * CELL * 4];
	int index;
	int count;
	glReadPixels(cellx + x, celly + y, size, size, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
	count = 0;
	for (index = 0; index < size * size; index++)
		if (pixels[index * 4] > 127)
			count++;
	return count;
}

static int HasExtension(const char *name)
{
	const char *list;
	const char *found;
	size_t length;
	list = (const char *)glGetString(GL_EXTENSIONS);
	if (!list)
		return 0;
	length = strlen(name);
	for (found = strstr(list, name); found; found = strstr(found + 1, name))
		if ((found == list || found[-1] == ' ') && (found[length] == ' ' || found[length] == 0))
			return 1;
	return 0;
}

static int VersionAtLeast(int major, int minor)
{
	const char *version;
	int vmajor;
	int vminor;
	version = (const char *)glGetString(GL_VERSION);
	if (!version || sscanf(version, "%d.%d", &vmajor, &vminor) != 2)
		return 0;
	return vmajor > major || (vmajor == major && vminor >= minor);
}

/* ---- state ---- */

static void SetWindowProjection(void)
{
	glMatrixMode(GL_PROJECTION);
	glLoadIdentity();
	glOrtho(0, WIDTH, 0, HEIGHT, -10, 10);
	glMatrixMode(GL_MODELVIEW);
	glLoadIdentity();
}

/* Puts back everything any test may have changed. */
static void ResetState(void)
{
	int unit;
	glDisable(GL_BLEND);
	glBlendFunc(GL_ONE, GL_ZERO);
	if (entries[E_BLENDEQUATION].address)
		FN(PFNBLENDEQUATION, E_BLENDEQUATION)(GL_FUNC_ADD);
	if (entries[E_BLENDCOLOR].address)
		FN(PFNBLENDCOLOR, E_BLENDCOLOR)(0, 0, 0, 0);
	glDisable(GL_DEPTH_TEST);
	glDepthFunc(GL_LESS);
	glDisable(GL_STENCIL_TEST);
	glStencilFunc(GL_ALWAYS, 0, 0xffffffff);
	glStencilOp(GL_KEEP, GL_KEEP, GL_KEEP);
	glStencilMask(0xffffffff);
	glDisable(GL_FOG);
	glFogi(GL_FOG_MODE, GL_EXP);
	glFogf(GL_FOG_START, 0);
	glFogf(GL_FOG_END, 1);
	glFogi(GL_FOG_COORDINATE_SOURCE, GL_FRAGMENT_DEPTH);
	glDisable(GL_COLOR_SUM);
	if (entries[E_POINTPARAMETERF].address && entries[E_POINTPARAMETERFV].address) {
		GLfloat attenuation[3] = { 1, 0, 0 };
		FN(PFNPOINTPARAMETERFV, E_POINTPARAMETERFV)(GL_POINT_DISTANCE_ATTENUATION, attenuation);
		FN(PFNPOINTPARAMETERF, E_POINTPARAMETERF)(GL_POINT_SIZE_MIN, 0);
		FN(PFNPOINTPARAMETERF, E_POINTPARAMETERF)(GL_POINT_SIZE_MAX, 64);
	}
	glDisable(GL_ALPHA_TEST);
	glDisable(GL_CULL_FACE);
	glDisable(GL_LIGHTING);
	glDisable(GL_DITHER);
	glShadeModel(GL_SMOOTH);
	glPointSize(1);
	glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
	glDisableClientState(GL_VERTEX_ARRAY);
	glDisableClientState(GL_COLOR_ARRAY);
	glDisableClientState(GL_TEXTURE_COORD_ARRAY);
	for (unit = 1; unit >= 0; unit--) {
		if (entries[E_ACTIVETEXTURE].address)
			FN(PFNACTIVETEXTURE, E_ACTIVETEXTURE)(GL_TEXTURE0 + unit);
		else if (unit)
			continue;
		glDisable(GL_TEXTURE_2D);
		glBindTexture(GL_TEXTURE_2D, 0);
		glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
		glTexEnvf(GL_TEXTURE_FILTER_CONTROL, GL_TEXTURE_LOD_BIAS, 0);
	}
	glColor4f(1, 1, 1, 1);
	SetWindowProjection();
	glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
	glPixelStorei(GL_PACK_ALIGNMENT, 1);
	while (glGetError() != GL_NO_ERROR)
		;
}

/* Clears this test's cell to a colour (and depth 1, stencil 0). */
static void ClearCell(float r, float g, float b, float a)
{
	glEnable(GL_SCISSOR_TEST);
	glScissor(cellx, celly, CELL, CELL);
	glClearColor(r, g, b, a);
	glClearDepth(1);
	glClearStencil(0);
	glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
	glDisable(GL_SCISSOR_TEST);
}

/* An axis-aligned rectangle in cell pixels, with texture coordinates s0..s1, t0..t1. */
static void Rect(int x, int y, int w, int h, float s0, float t0, float s1, float t1)
{
	float x0 = (float)(cellx + x);
	float y0 = (float)(celly + y);
	glBegin(GL_QUADS);
	glTexCoord2f(s0, t0); glVertex2f(x0, y0);
	glTexCoord2f(s1, t0); glVertex2f(x0 + w, y0);
	glTexCoord2f(s1, t1); glVertex2f(x0 + w, y0 + h);
	glTexCoord2f(s0, t1); glVertex2f(x0, y0 + h);
	glEnd();
}

static GLuint MakeTexture(int width, int height, const GLubyte *rgba, GLenum filter)
{
	GLuint texture;
	glGenTextures(1, &texture);
	glBindTexture(GL_TEXTURE_2D, texture);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, filter);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
	glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
	return texture;
}

static void FillTexels(GLubyte *texels, int count, int r, int g, int b)
{
	int index;
	for (index = 0; index < count; index++) {
		texels[index * 4] = (GLubyte)r;
		texels[index * 4 + 1] = (GLubyte)g;
		texels[index * 4 + 2] = (GLubyte)b;
		texels[index * 4 + 3] = 255;
	}
}

static int NeedEntry(int index)
{
	if (entries[index].address)
		return 1;
	Fail("no entry point %s or %s", entries[index].core, entries[index].alias);
	return 0;
}

/* ---- tests: harness sanity (GL 1.1 - 1.3) ---- */

static void TestClear(void)
{
	ClearCell(1, 0, 0, 1);
	ExpectPixel("clear", 16, 16, 255, 0, 0, -1, 2);
}

static void TestFlatQuad(void)
{
	ClearCell(0, 0, 0, 1);
	glColor3f(0, 1, 0);
	Rect(8, 8, 16, 16, 0, 0, 1, 1);
	CheckError("glBegin/glEnd");
	ExpectPixel("inside", 16, 16, 0, 255, 0, -1, 2);
	ExpectPixel("outside", 4, 4, 0, 0, 0, -1, 2);
	ExpectPixel("first column", 8, 16, 0, 255, 0, -1, 2);
	ExpectPixel("past last column", 24, 16, 0, 0, 0, -1, 2);
}

static void TestTextureReplace(void)
{
	GLubyte texels[4 * 4] = { 255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255 };
	GLuint texture;
	ClearCell(0, 0, 0, 1);
	texture = MakeTexture(2, 2, texels, GL_NEAREST);
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
	Rect(0, 0, 16, 16, 0, 0, 1, 1);
	CheckError("textured quad");
	ExpectPixel("texel 0,0", 4, 4, 255, 0, 0, -1, 2);
	ExpectPixel("texel 1,0", 12, 4, 0, 255, 0, -1, 2);
	ExpectPixel("texel 0,1", 4, 12, 0, 0, 255, -1, 2);
	ExpectPixel("texel 1,1", 12, 12, 255, 255, 255, -1, 2);
	glDeleteTextures(1, &texture);
}

static void TestMultitexture(void)
{
	GLubyte red[4] = { 255, 128, 0, 255 };
	GLubyte half[4] = { 128, 255, 255, 255 };
	GLuint textures[2];
	if (!NeedEntry(E_ACTIVETEXTURE) || !NeedEntry(E_MULTITEXCOORD2F))
		return;
	ClearCell(0, 0, 0, 1);
	FN(PFNACTIVETEXTURE, E_ACTIVETEXTURE)(GL_TEXTURE0);
	textures[0] = MakeTexture(1, 1, red, GL_NEAREST);
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
	FN(PFNACTIVETEXTURE, E_ACTIVETEXTURE)(GL_TEXTURE1);
	textures[1] = MakeTexture(1, 1, half, GL_NEAREST);
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
	Rect(0, 0, 16, 16, 0, 0, 1, 1);
	CheckError("two texture units");
	ExpectPixel("unit0 x unit1", 8, 8, 128, 128, 0, -1, 3);
	glDeleteTextures(2, textures);
}

static void TestCombineBasic(void)
{
	GLubyte red[4] = { 255, 0, 0, 255 };
	GLubyte blue[4] = { 0, 0, 255, 255 };
	GLuint textures[2];
	if (!NeedEntry(E_ACTIVETEXTURE))
		return;
	ClearCell(0, 0, 0, 1);
	FN(PFNACTIVETEXTURE, E_ACTIVETEXTURE)(GL_TEXTURE0);
	textures[0] = MakeTexture(1, 1, red, GL_NEAREST);
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
	FN(PFNACTIVETEXTURE, E_ACTIVETEXTURE)(GL_TEXTURE1);
	textures[1] = MakeTexture(1, 1, blue, GL_NEAREST);
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_COMBINE);
	glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_RGB, GL_REPLACE);
	glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE0_RGB, GL_PREVIOUS);
	glTexEnvi(GL_TEXTURE_ENV, GL_OPERAND0_RGB, GL_SRC_COLOR);
	Rect(0, 0, 16, 16, 0, 0, 1, 1);
	glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE0_RGB, GL_TEXTURE);
	Rect(16, 0, 16, 16, 0, 0, 1, 1);
	CheckError("GL_COMBINE");
	ExpectPixel("combine replace previous", 8, 8, 255, 0, 0, -1, 2);
	ExpectPixel("combine replace texture", 24, 8, 0, 0, 255, -1, 2);
	glDeleteTextures(2, textures);
}

static void TestDrawPixels(void)
{
	GLubyte pixels[2 * 2 * 4];
	FillTexels(pixels, 4, 255, 0, 255);
	ClearCell(0, 0, 0, 1);
	glRasterPos2i(cellx + 10, celly + 10);
	glDrawPixels(2, 2, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
	CheckError("glDrawPixels");
	ExpectPixel("drawn", 10, 10, 255, 0, 255, -1, 2);
	ExpectPixel("drawn", 11, 11, 255, 0, 255, -1, 2);
	ExpectPixel("beside", 12, 10, 0, 0, 0, -1, 2);
}

/* ---- tests: GL 1.4 ---- */

static void TestVersionString(void)
{
	const char *version;
	version = (const char *)glGetString(GL_VERSION);
	if (!VersionAtLeast(1, 4))
		Fail("GL_VERSION is \"%s\"", version ? version : "(null)");
}

static void TestEntryPoints(void)
{
	char missing[400];
	int index;
	missing[0] = 0;
	for (index = 0; index < E_COUNT; index++)
		if (!strcmp(entries[index].version, "1.4") && !entries[index].corefound &&
			strlen(missing) + strlen(entries[index].core) + 2 < sizeof(missing)) {
			strcat(missing, " ");
			strcat(missing, entries[index].core);
		}
	if (missing[0])
		Fail("core names not exported:%s", missing);
}

/* Level 2 of a 4 x 4 red/blue checkerboard, when mipmaps are generated, is purple.
   Without them the texture is incomplete, texturing turns off and the quad stays green. */
static void TestGenerateMipmap(void)
{
	GLubyte texels[16 * 4];
	GLuint texture;
	int index;
	for (index = 0; index < 16; index++) {
		int red = ((index & 1) ^ ((index >> 2) & 1)) != 0;
		texels[index * 4] = red ? 255 : 0;
		texels[index * 4 + 1] = 0;
		texels[index * 4 + 2] = red ? 0 : 255;
		texels[index * 4 + 3] = 255;
	}
	ClearCell(0, 0, 0, 1);
	glGenTextures(1, &texture);
	glBindTexture(GL_TEXTURE_2D, texture);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST_MIPMAP_NEAREST);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
	glTexParameteri(GL_TEXTURE_2D, GL_GENERATE_MIPMAP, GL_TRUE);
	CheckError("glTexParameteri(GL_GENERATE_MIPMAP)");
	glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, texels);
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
	/* 4 texels per pixel: lod 2, the 1 x 1 level. An incomplete texture would leave it white. */
	glColor3f(1, 1, 1);
	Rect(0, 0, 8, 8, 0, 0, 8, 8);
	CheckError("drawing");
	ExpectPixel("1x1 level", 4, 4, 128, 0, 128, -1, 12);
	glDeleteTextures(1, &texture);
}

/* A 2 x 1 red, green texture drawn with s from 0 to 2 over 4 pixels:
   mirrored repeat gives red green green red, plain repeat red green red green. */
static void TestMirroredRepeat(void)
{
	GLubyte texels[2 * 4] = { 255, 0, 0, 255, 0, 255, 0, 255 };
	GLuint texture;
	ClearCell(0, 0, 0, 1);
	texture = MakeTexture(2, 1, texels, GL_NEAREST);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_MIRRORED_REPEAT);
	CheckError("glTexParameteri(GL_MIRRORED_REPEAT)");
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
	Rect(0, 0, 16, 4, 0, 0, 2, 1);
	ExpectPixel("s 0.25", 2, 2, 255, 0, 0, -1, 2);
	ExpectPixel("s 0.75", 6, 2, 0, 255, 0, -1, 2);
	ExpectPixel("s 1.25", 10, 2, 0, 255, 0, -1, 2);
	ExpectPixel("s 1.75", 14, 2, 255, 0, 0, -1, 2);
	glDeleteTextures(1, &texture);
}

/* Unit 1 reads unit 0's texture directly (GL_SOURCE0_RGB = GL_TEXTURE0). */
static void TestEnvCrossbar(void)
{
	GLubyte red[4] = { 255, 0, 0, 255 };
	GLubyte blue[4] = { 0, 0, 255, 255 };
	GLuint textures[2];
	if (!NeedEntry(E_ACTIVETEXTURE))
		return;
	ClearCell(0, 0, 0, 1);
	FN(PFNACTIVETEXTURE, E_ACTIVETEXTURE)(GL_TEXTURE0);
	textures[0] = MakeTexture(1, 1, red, GL_NEAREST);
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
	FN(PFNACTIVETEXTURE, E_ACTIVETEXTURE)(GL_TEXTURE1);
	textures[1] = MakeTexture(1, 1, blue, GL_NEAREST);
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_COMBINE);
	glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_RGB, GL_REPLACE);
	glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE0_RGB, GL_TEXTURE0);
	glTexEnvi(GL_TEXTURE_ENV, GL_OPERAND0_RGB, GL_SRC_COLOR);
	CheckError("glTexEnvi(GL_SOURCE0_RGB, GL_TEXTURE0)");
	/* Unit 0 modulates green into red (black), so only a real crossbar read of
	   texture 0 gives pure red here. */
	glColor3f(0, 1, 0);
	Rect(0, 0, 16, 16, 0, 0, 1, 1);
	ExpectPixel("unit 1 = texture 0", 8, 8, 255, 0, 0, -1, 2);
	glDeleteTextures(2, textures);
}

static GLuint MakeLevelsTexture(void)
{
	static const int colors[4][3] = { { 255, 0, 0 }, { 0, 255, 0 }, { 0, 0, 255 }, { 255, 255, 255 } };
	GLubyte texels[8 * 8 * 4];
	GLuint texture;
	int level;
	glGenTextures(1, &texture);
	glBindTexture(GL_TEXTURE_2D, texture);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST_MIPMAP_NEAREST);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
	for (level = 0; level < 4; level++) {
		FillTexels(texels, (8 >> level) * (8 >> level), colors[level][0], colors[level][1], colors[level][2]);
		glTexImage2D(GL_TEXTURE_2D, level, GL_RGBA, 8 >> level, 8 >> level, 0, GL_RGBA, GL_UNSIGNED_BYTE, texels);
	}
	return texture;
}

/* Levels are red, green, blue, white. An 8 x 8 texture on 4 x 4 pixels is lod 1 (green),
   so a bias of 1 picks blue and 2 white. The base lod stays clear of the magnification
   switch (lod 0), where drivers differ. 1.4 has the bias in the texture environment. */
static void TestLodBiasEnv(void)
{
	GLuint texture;
	GLfloat maximum;
	ClearCell(0, 0, 0, 1);
	maximum = 0;
	glGetFloatv(GL_MAX_TEXTURE_LOD_BIAS, &maximum);
	CheckError("glGetFloatv(GL_MAX_TEXTURE_LOD_BIAS)");
	if (maximum < 2)
		Fail("GL_MAX_TEXTURE_LOD_BIAS is %g", maximum);
	texture = MakeLevelsTexture();
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
	Rect(0, 0, 4, 4, 0, 0, 1, 1);
	glTexEnvf(GL_TEXTURE_FILTER_CONTROL, GL_TEXTURE_LOD_BIAS, 1);
	CheckError("glTexEnvf(GL_TEXTURE_LOD_BIAS)");
	Rect(16, 0, 4, 4, 0, 0, 1, 1);
	glTexEnvf(GL_TEXTURE_FILTER_CONTROL, GL_TEXTURE_LOD_BIAS, 2);
	Rect(16, 16, 4, 4, 0, 0, 1, 1);
	ExpectPixel("no bias", 2, 2, 0, 255, 0, -1, 2);
	ExpectPixel("bias 1", 18, 2, 0, 0, 255, -1, 2);
	ExpectPixel("bias 2", 18, 18, 255, 255, 255, -1, 2);
	glDeleteTextures(1, &texture);
}

/* The per-texture bias (glTexParameterf GL_TEXTURE_LOD_BIAS) is also core in 1.4:
   lod 1 plus 1 picks blue. */
static void TestLodBiasTexture(void)
{
	GLuint texture;
	ClearCell(0, 0, 0, 1);
	texture = MakeLevelsTexture();
	glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_LOD_BIAS, 1);
	CheckError("glTexParameterf(GL_TEXTURE_LOD_BIAS)");
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
	Rect(0, 0, 4, 4, 0, 0, 1, 1);
	ExpectPixel("texture bias 1", 2, 2, 0, 0, 255, -1, 2);
	glDeleteTextures(1, &texture);
}

/* Colour from the source, alpha kept from the destination, and the other way round. */
static void TestBlendFuncSeparate(void)
{
	if (!NeedEntry(E_BLENDFUNCSEPARATE))
		return;
	if (alphabits < 8) {
		Fail("SKIP window has %d alpha bits", alphabits);
		return;
	}
	ClearCell(0, 0, 0, 0.5f);
	glEnable(GL_BLEND);
	FN(PFNBLENDFUNCSEPARATE, E_BLENDFUNCSEPARATE)(GL_ONE, GL_ZERO, GL_ZERO, GL_ONE);
	CheckError("glBlendFuncSeparate");
	glColor4f(1, 0, 0, 1);
	Rect(0, 0, 8, 8, 0, 0, 1, 1);
	FN(PFNBLENDFUNCSEPARATE, E_BLENDFUNCSEPARATE)(GL_ZERO, GL_ONE, GL_ONE, GL_ZERO);
	Rect(16, 0, 8, 8, 0, 0, 1, 1);
	ExpectPixel("rgb src, alpha dst", 4, 4, 255, 0, 0, 128, 3);
	ExpectPixel("rgb dst, alpha src", 20, 4, 0, 0, 0, 255, 3);
}

/* GL_SRC_COLOR as a source factor and GL_DST_COLOR as a destination factor (NV_blend_square). */
static void TestBlendSquare(void)
{
	ClearCell(0.5f, 0.5f, 0.5f, 1);
	glEnable(GL_BLEND);
	glBlendFunc(GL_SRC_COLOR, GL_ZERO);
	CheckError("glBlendFunc(GL_SRC_COLOR, GL_ZERO)");
	glColor3f(0.5f, 1, 0);
	Rect(0, 0, 8, 8, 0, 0, 1, 1);
	glBlendFunc(GL_ZERO, GL_DST_COLOR);
	CheckError("glBlendFunc(GL_ZERO, GL_DST_COLOR)");
	Rect(16, 0, 8, 8, 0, 0, 1, 1);
	ExpectPixel("src * src", 4, 4, 64, 255, 0, -1, 4);
	ExpectPixel("dst * dst", 20, 4, 64, 64, 64, -1, 4);
}

static void TestBlendColor(void)
{
	if (!NeedEntry(E_BLENDCOLOR))
		return;
	ClearCell(0, 0, 0, 1);
	glEnable(GL_BLEND);
	FN(PFNBLENDCOLOR, E_BLENDCOLOR)(0.25f, 0.5f, 1, 1);
	glBlendFunc(GL_CONSTANT_COLOR, GL_ZERO);
	CheckError("glBlendColor / GL_CONSTANT_COLOR");
	glColor3f(1, 1, 1);
	Rect(0, 0, 8, 8, 0, 0, 1, 1);
	ExpectPixel("white x constant", 4, 4, 64, 128, 255, -1, 4);
}

static void TestBlendEquation(void)
{
	static const GLenum modes[4] = { GL_FUNC_SUBTRACT, GL_FUNC_REVERSE_SUBTRACT, GL_MIN, GL_MAX };
	static const char *const names[4] = { "subtract", "reverse subtract", "min", "max" };
	static const int expected[4][3] = { { 0, 64, 0 }, { 64, 0, 0 }, { 64, 128, 128 }, { 128, 191, 128 } };
	int index;
	if (!NeedEntry(E_BLENDEQUATION))
		return;
	ClearCell(0.5f, 0.5f, 0.5f, 1);
	glEnable(GL_BLEND);
	glBlendFunc(GL_ONE, GL_ONE);
	glColor3f(0.25f, 0.75f, 0.5f);
	for (index = 0; index < 4; index++) {
		FN(PFNBLENDEQUATION, E_BLENDEQUATION)(modes[index]);
		CheckError(names[index]);
		Rect(index * 8, 0, 8, 8, 0, 0, 1, 1);
	}
	for (index = 0; index < 4; index++)
		ExpectPixel(names[index], index * 8 + 4, 4, expected[index][0], expected[index][1], expected[index][2], -1, 4);
}

static void TestSecondaryColor(void)
{
	if (!NeedEntry(E_SECONDARYCOLOR3F))
		return;
	ClearCell(0, 0, 0, 1);
	glEnable(GL_COLOR_SUM);
	CheckError("glEnable(GL_COLOR_SUM)");
	glColor3f(0.5f, 0, 0);
	FN(PFNSECONDARYCOLOR3F, E_SECONDARYCOLOR3F)(0, 0.5f, 0);
	Rect(0, 0, 8, 8, 0, 0, 1, 1);
	glDisable(GL_COLOR_SUM);
	Rect(16, 0, 8, 8, 0, 0, 1, 1);
	ExpectPixel("primary + secondary", 4, 4, 128, 128, 0, -1, 4);
	ExpectPixel("color sum off", 20, 4, 128, 0, 0, -1, 4);
}

/* Linear fog from 0 to 1, red object, blue fog. The fog coordinate decides the mix;
   with the default fragment-depth source the quad (eye z 0) would stay red. */
static void TestFogCoord(void)
{
	GLfloat blue[4] = { 0, 0, 1, 1 };
	if (!NeedEntry(E_FOGCOORDF))
		return;
	ClearCell(0, 0, 0, 1);
	glEnable(GL_FOG);
	glFogi(GL_FOG_MODE, GL_LINEAR);
	glFogf(GL_FOG_START, 0);
	glFogf(GL_FOG_END, 1);
	glFogfv(GL_FOG_COLOR, blue);
	glFogi(GL_FOG_COORDINATE_SOURCE, GL_FOG_COORDINATE);
	CheckError("glFogi(GL_FOG_COORDINATE_SOURCE)");
	glColor3f(1, 0, 0);
	FN(PFNFOGCOORDF, E_FOGCOORDF)(0.25f);
	Rect(0, 0, 8, 8, 0, 0, 1, 1);
	FN(PFNFOGCOORDF, E_FOGCOORDF)(0.75f);
	Rect(16, 0, 8, 8, 0, 0, 1, 1);
	glFogi(GL_FOG_COORDINATE_SOURCE, GL_FRAGMENT_DEPTH);
	Rect(16, 16, 8, 8, 0, 0, 1, 1);
	ExpectPixel("fog coord 0.25", 4, 4, 191, 0, 64, -1, 8);
	ExpectPixel("fog coord 0.75", 20, 4, 64, 0, 191, -1, 8);
	ExpectPixel("fragment depth 0", 20, 20, 255, 0, 0, -1, 8);
}

/* A size 8 point at eye distance 2 with attenuation (0, 0, 1) is 8 / 2 = 4 pixels wide. */
static void DrawPointAtEye(int x, int y)
{
	glMatrixMode(GL_PROJECTION);
	glLoadIdentity();
	/* Eye (0, 0) lands on the pixel corner (cellx + x, celly + y). */
	glOrtho(-(cellx + x), WIDTH - (cellx + x), -(celly + y), HEIGHT - (celly + y), 0, 10);
	glMatrixMode(GL_MODELVIEW);
	glLoadIdentity();
	glBegin(GL_POINTS);
	glVertex3f(0, 0, -2);
	glEnd();
	SetWindowProjection();
}

static void TestPointParameters(void)
{
	GLfloat quadratic[3] = { 0, 0, 1 };
	GLfloat constant[3] = { 1, 0, 0 };
	int plain;
	int attenuated;
	int clamped;
	if (!NeedEntry(E_POINTPARAMETERF) || !NeedEntry(E_POINTPARAMETERFV))
		return;
	ClearCell(0, 0, 0, 1);
	glColor3f(1, 1, 1);
	glPointSize(8);
	DrawPointAtEye(8, 8);
	FN(PFNPOINTPARAMETERFV, E_POINTPARAMETERFV)(GL_POINT_DISTANCE_ATTENUATION, quadratic);
	CheckError("glPointParameterfv(GL_POINT_DISTANCE_ATTENUATION)");
	DrawPointAtEye(24, 8);
	FN(PFNPOINTPARAMETERFV, E_POINTPARAMETERFV)(GL_POINT_DISTANCE_ATTENUATION, constant);
	FN(PFNPOINTPARAMETERF, E_POINTPARAMETERF)(GL_POINT_SIZE_MAX, 2);
	CheckError("glPointParameterf(GL_POINT_SIZE_MAX)");
	DrawPointAtEye(8, 24);
	FN(PFNPOINTPARAMETERF, E_POINTPARAMETERF)(GL_POINT_SIZE_MAX, 64);
	plain = CountLit(0, 0, 16);
	attenuated = CountLit(16, 0, 16);
	clamped = CountLit(0, 16, 16);
	if (plain < 49 || plain > 81)
		Fail("size 8 point covers %d pixels, expected 64", plain);
	else if (attenuated < 9 || attenuated > 25)
		Fail("attenuated point covers %d pixels, expected 16 (plain %d)", attenuated, plain);
	else if (clamped < 1 || clamped > 9)
		Fail("point clamped to size 2 covers %d pixels, expected 4", clamped);
}

/* glWindowPos2i ignores the matrices: the raster position lands on the window pixel. */
static void TestWindowPos(void)
{
	GLubyte pixels[2 * 2 * 4];
	GLfloat position[4];
	if (!NeedEntry(E_WINDOWPOS2I))
		return;
	FillTexels(pixels, 4, 0, 255, 255);
	ClearCell(0, 0, 0, 1);
	glMatrixMode(GL_MODELVIEW);
	glTranslatef(1000, 1000, 0);
	FN(PFNWINDOWPOS2I, E_WINDOWPOS2I)(cellx + 6, celly + 6);
	CheckError("glWindowPos2i");
	glGetFloatv(GL_CURRENT_RASTER_POSITION, position);
	if ((int)position[0] != cellx + 6 || (int)position[1] != celly + 6)
		Fail("raster position %g,%g, expected %d,%d", position[0], position[1], cellx + 6, celly + 6);
	glDrawPixels(2, 2, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
	glLoadIdentity();
	ExpectPixel("drawn at window pos", 6, 6, 0, 255, 255, -1, 2);
	ExpectPixel("drawn at window pos", 7, 7, 0, 255, 255, -1, 2);
}

static void TestMultiDrawArrays(void)
{
	GLfloat vertices[8 * 2];
	GLint first[2] = { 0, 4 };
	GLsizei count[2] = { 4, 4 };
	int quad;
	if (!NeedEntry(E_MULTIDRAWARRAYS))
		return;
	for (quad = 0; quad < 2; quad++) {
		float x = (float)(cellx + quad * 16);
		float y = (float)celly;
		vertices[quad * 8 + 0] = x;     vertices[quad * 8 + 1] = y;
		vertices[quad * 8 + 2] = x + 8; vertices[quad * 8 + 3] = y;
		vertices[quad * 8 + 4] = x + 8; vertices[quad * 8 + 5] = y + 8;
		vertices[quad * 8 + 6] = x;     vertices[quad * 8 + 7] = y + 8;
	}
	ClearCell(0, 0, 0, 1);
	glColor3f(1, 1, 0);
	glEnableClientState(GL_VERTEX_ARRAY);
	glVertexPointer(2, GL_FLOAT, 0, vertices);
	FN(PFNMULTIDRAWARRAYS, E_MULTIDRAWARRAYS)(GL_QUADS, first, count, 2);
	CheckError("glMultiDrawArrays");
	glDisableClientState(GL_VERTEX_ARRAY);
	ExpectPixel("first quad", 4, 4, 255, 255, 0, -1, 2);
	ExpectPixel("second quad", 20, 4, 255, 255, 0, -1, 2);
	ExpectPixel("between", 12, 4, 0, 0, 0, -1, 2);
}

static void TestMultiDrawElements(void)
{
	GLfloat vertices[8 * 2];
	GLushort first[4] = { 0, 1, 2, 3 };
	GLushort second[4] = { 4, 5, 6, 7 };
	const GLvoid *indices[2];
	GLsizei count[2] = { 4, 4 };
	int quad;
	if (!NeedEntry(E_MULTIDRAWELEMENTS))
		return;
	indices[0] = first;
	indices[1] = second;
	for (quad = 0; quad < 2; quad++) {
		float x = (float)(cellx + quad * 16);
		float y = (float)(celly + 16);
		vertices[quad * 8 + 0] = x;     vertices[quad * 8 + 1] = y;
		vertices[quad * 8 + 2] = x + 8; vertices[quad * 8 + 3] = y;
		vertices[quad * 8 + 4] = x + 8; vertices[quad * 8 + 5] = y + 8;
		vertices[quad * 8 + 6] = x;     vertices[quad * 8 + 7] = y + 8;
	}
	ClearCell(0, 0, 0, 1);
	glColor3f(1, 0, 1);
	glEnableClientState(GL_VERTEX_ARRAY);
	glVertexPointer(2, GL_FLOAT, 0, vertices);
	FN(PFNMULTIDRAWELEMENTS, E_MULTIDRAWELEMENTS)(GL_QUADS, count, GL_UNSIGNED_SHORT, indices, 2);
	CheckError("glMultiDrawElements");
	glDisableClientState(GL_VERTEX_ARRAY);
	ExpectPixel("first quad", 4, 20, 255, 0, 255, -1, 2);
	ExpectPixel("second quad", 20, 20, 255, 0, 255, -1, 2);
}

/* Decrementing a cleared (0) stencil wraps to all ones; incrementing that wraps back to 0. */
static void TestStencilWrap(void)
{
	GLuint ones;
	if (stencilbits < 1) {
		Fail("SKIP window has no stencil buffer");
		return;
	}
	ones = (1u << stencilbits) - 1;
	ClearCell(0, 0, 0, 1);
	glEnable(GL_STENCIL_TEST);
	glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_FALSE);
	glStencilFunc(GL_ALWAYS, 0, ones);
	glStencilOp(GL_KEEP, GL_KEEP, GL_DECR_WRAP);
	CheckError("glStencilOp(GL_DECR_WRAP)");
	Rect(0, 0, 16, 8, 0, 0, 1, 1);
	glStencilOp(GL_KEEP, GL_KEEP, GL_INCR_WRAP);
	CheckError("glStencilOp(GL_INCR_WRAP)");
	Rect(8, 0, 8, 8, 0, 0, 1, 1);
	glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
	glStencilOp(GL_KEEP, GL_KEEP, GL_KEEP);
	glColor3f(0, 1, 0);
	glStencilFunc(GL_EQUAL, (GLint)ones, ones);
	Rect(0, 0, 32, 8, 0, 0, 1, 1);
	glColor3f(1, 0, 0);
	glStencilFunc(GL_EQUAL, 0, ones);
	Rect(0, 0, 32, 8, 0, 0, 1, 1);
	ExpectPixel("0 - 1 wraps to max", 4, 4, 0, 255, 0, -1, 2);
	ExpectPixel("max + 1 wraps to 0", 12, 4, 255, 0, 0, -1, 2);
	ExpectPixel("untouched stays 0", 20, 4, 255, 0, 0, -1, 2);
}

static GLuint MakeDepthTexture(void)
{
	GLfloat depths[2] = { 0.25f, 0.75f };
	GLuint texture;
	glGenTextures(1, &texture);
	glBindTexture(GL_TEXTURE_2D, texture);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
	glTexImage2D(GL_TEXTURE_2D, 0, GL_DEPTH_COMPONENT, 2, 1, 0, GL_DEPTH_COMPONENT, GL_FLOAT, depths);
	return texture;
}

static void DepthRect(int x, int y, float r)
{
	float x0 = (float)(cellx + x);
	float y0 = (float)(celly + y);
	glBegin(GL_QUADS);
	glTexCoord3f(0, 0, r); glVertex2f(x0, y0);
	glTexCoord3f(1, 0, r); glVertex2f(x0 + 16, y0);
	glTexCoord3f(1, 1, r); glVertex2f(x0 + 16, y0 + 8);
	glTexCoord3f(0, 1, r); glVertex2f(x0, y0 + 8);
	glEnd();
}

/* A 2 x 1 depth texture (0.25, 0.75) sampled as luminance. */
static void TestDepthTexture(void)
{
	GLuint texture;
	ClearCell(0, 0, 0, 1);
	texture = MakeDepthTexture();
	CheckError("glTexImage2D(GL_DEPTH_COMPONENT)");
	glTexParameteri(GL_TEXTURE_2D, GL_DEPTH_TEXTURE_MODE, GL_LUMINANCE);
	CheckError("glTexParameteri(GL_DEPTH_TEXTURE_MODE)");
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
	DepthRect(0, 0, 0.5f);
	ExpectPixel("depth 0.25", 4, 4, 64, 64, 64, -1, 4);
	ExpectPixel("depth 0.75", 12, 4, 191, 191, 191, -1, 4);
	glDeleteTextures(1, &texture);
}

/* The same texture compared with r = 0.5 using GL_LEQUAL: 0.5 <= 0.25 fails, 0.5 <= 0.75 passes. */
static void TestShadow(void)
{
	GLuint texture;
	ClearCell(0, 0, 1, 1);
	texture = MakeDepthTexture();
	glTexParameteri(GL_TEXTURE_2D, GL_DEPTH_TEXTURE_MODE, GL_LUMINANCE);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_MODE, GL_COMPARE_R_TO_TEXTURE);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_FUNC, GL_LEQUAL);
	CheckError("glTexParameteri(GL_TEXTURE_COMPARE_MODE)");
	glEnable(GL_TEXTURE_2D);
	glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
	DepthRect(0, 0, 0.5f);
	glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_COMPARE_FUNC, GL_GEQUAL);
	DepthRect(0, 16, 0.5f);
	ExpectPixel("0.5 <= 0.25", 4, 4, 0, 0, 0, -1, 2);
	ExpectPixel("0.5 <= 0.75", 12, 4, 255, 255, 255, -1, 2);
	ExpectPixel("0.5 >= 0.25", 4, 20, 255, 255, 255, -1, 2);
	ExpectPixel("0.5 >= 0.75", 12, 20, 0, 0, 0, -1, 2);
	glDeleteTextures(1, &texture);
}

/* Extensions a 1.4 implementation normally still lists; games often check these names
   instead of the version. Reports which are missing. */
static void TestExtensionStrings(void)
{
	static const char *const names[] = {
		"GL_SGIS_generate_mipmap", "GL_ARB_texture_mirrored_repeat", "GL_ARB_texture_env_crossbar",
		"GL_EXT_texture_lod_bias", "GL_EXT_blend_func_separate", "GL_EXT_blend_color", "GL_EXT_blend_minmax",
		"GL_EXT_blend_subtract", "GL_NV_blend_square", "GL_EXT_secondary_color", "GL_EXT_fog_coord",
		"GL_ARB_point_parameters", "GL_ARB_window_pos", "GL_EXT_multi_draw_arrays", "GL_EXT_stencil_wrap",
		"GL_ARB_depth_texture", "GL_ARB_shadow"
	};
	char missing[600];
	unsigned index;
	missing[0] = 0;
	for (index = 0; index < sizeof(names) / sizeof(names[0]); index++)
		if (!HasExtension(names[index])) {
			strcat(missing, " ");
			strcat(missing, names[index]);
		}
	if (missing[0])
		Fail("not listed:%s", missing);
}

/* ---- driver ---- */

typedef struct Test {
	const char *name;
	void (*run)(void);
} Test;

static const Test tests[] = {
	{ "base.clear", TestClear },
	{ "base.flat_quad", TestFlatQuad },
	{ "base.texture_replace", TestTextureReplace },
	{ "base.multitexture", TestMultitexture },
	{ "base.combine", TestCombineBasic },
	{ "base.drawpixels", TestDrawPixels },
	{ "gl14.version", TestVersionString },
	{ "gl14.entry_points", TestEntryPoints },
	{ "gl14.extension_strings", TestExtensionStrings },
	{ "gl14.generate_mipmap", TestGenerateMipmap },
	{ "gl14.mirrored_repeat", TestMirroredRepeat },
	{ "gl14.env_crossbar", TestEnvCrossbar },
	{ "gl14.lod_bias_env", TestLodBiasEnv },
	{ "gl14.lod_bias_texture", TestLodBiasTexture },
	{ "gl14.blend_func_separate", TestBlendFuncSeparate },
	{ "gl14.blend_square", TestBlendSquare },
	{ "gl14.blend_color", TestBlendColor },
	{ "gl14.blend_equation", TestBlendEquation },
	{ "gl14.secondary_color", TestSecondaryColor },
	{ "gl14.fog_coord", TestFogCoord },
	{ "gl14.point_parameters", TestPointParameters },
	{ "gl14.window_pos", TestWindowPos },
	{ "gl14.multi_draw_arrays", TestMultiDrawArrays },
	{ "gl14.multi_draw_elements", TestMultiDrawElements },
	{ "gl14.stencil_wrap", TestStencilWrap },
	{ "gl14.depth_texture", TestDepthTexture },
	{ "gl14.shadow", TestShadow }
};

#define TESTCOUNT ((int)(sizeof(tests) / sizeof(tests[0])))

static int Selected(const char *name)
{
	int index;
	if (!filtercount)
		return 1;
	for (index = 0; index < filtercount; index++)
		if (!strncmp(name, filters[index], strlen(filters[index])))
			return 1;
	return 0;
}

static void RunTests(void)
{
	const char *string;
	int index;
	int entry;
	glGetIntegerv(GL_ALPHA_BITS, &alphabits);
	glGetIntegerv(GL_STENCIL_BITS, &stencilbits);
	glGetIntegerv(GL_DEPTH_BITS, &depthbits);
	string = (const char *)glGetString(GL_VERSION);
	Out("GLBENCH INFO version %s\n", string ? string : "(null)");
	string = (const char *)glGetString(GL_RENDERER);
	Out("GLBENCH INFO renderer %s\n", string ? string : "(null)");
	string = (const char *)glGetString(GL_VENDOR);
	Out("GLBENCH INFO vendor %s\n", string ? string : "(null)");
	Out("GLBENCH INFO bits alpha %d depth %d stencil %d\n", alphabits, depthbits, stencilbits);
	for (entry = 0; entry < E_COUNT; entry++)
		Out("GLBENCH INFO entry %s %s, %s %s\n", entries[entry].core, entries[entry].corefound ? "found" : "missing",
			entries[entry].alias, entries[entry].aliasfound ? "found" : "missing");
	glClearColor(0.2f, 0.2f, 0.2f, 1);
	glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
	for (index = 0; index < TESTCOUNT; index++) {
		if (!Selected(tests[index].name))
			continue;
		cellx = (cellindex % COLUMNS) * CELL;
		celly = HEIGHT - CELL - (cellindex / COLUMNS) * CELL;
		cellindex++;
		failtext[0] = 0;
		failextra = 0;
		ResetState();
		tests[index].run();
		CheckError("end of test");
		if (!failtext[0]) {
			passes++;
			Out("GLBENCH PASS %s\n", tests[index].name);
		} else if (!strncmp(failtext, "SKIP ", 5)) {
			skips++;
			Out("GLBENCH SKIP %s: %s\n", tests[index].name, failtext + 5);
		} else {
			failures++;
			if (failextra)
				Out("GLBENCH FAIL %s: %s (and %d more)\n", tests[index].name, failtext, failextra);
			else
				Out("GLBENCH FAIL %s: %s\n", tests[index].name, failtext);
		}
	}
	ResetState();
	Out("GLBENCH DONE pass %d fail %d skip %d\n", passes, failures, skips);
}

static int ran;

static void Display(void)
{
	if (!ran) {
		ran = 1;
		RunTests();
		glutSwapBuffers();
		if (outfile)
			fclose(outfile);
		outfile = NULL;
		if (!keepwindow)
			exit(failures ? 1 : 0);
	} else {
		glutSwapBuffers();
	}
}

static void Keyboard(unsigned char key, int x, int y)
{
	(void)x;
	(void)y;
	if (key == 27 || key == 'q')
		exit(failures ? 1 : 0);
}

int main(int argc, char **argv)
{
	int index;
	glutInit(&argc, argv);
	filters = (char **)malloc(sizeof(char *) * (argc + 1));
	for (index = 1; index < argc; index++) {
		if (!strcmp(argv[index], "-o") && index + 1 < argc)
			outfile = fopen(argv[++index], "a");
		else if (!strcmp(argv[index], "-k"))
			keepwindow = 1;
		else if (!strcmp(argv[index], "-l"))
			listonly = 1;
		else
			filters[filtercount++] = argv[index];
	}
	if (listonly) {
		for (index = 0; index < TESTCOUNT; index++)
			printf("%s\n", tests[index].name);
		return 0;
	}
	glutInitDisplayMode(GLUT_RGBA | GLUT_ALPHA | GLUT_DOUBLE | GLUT_DEPTH | GLUT_STENCIL);
	glutInitWindowSize(WIDTH, HEIGHT);
	glutCreateWindow("glbench");
	LookupEntries();
	glutDisplayFunc(Display);
	glutKeyboardFunc(Keyboard);
	glutMainLoop();
	return 0;
}
