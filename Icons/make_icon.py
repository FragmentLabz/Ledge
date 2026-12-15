"""Draws Island app icon options (1024x1024 PNG) in a few monochrome styles."""
import math
import sys
import cairocffi as cairo

S = 1024
# macOS icon grid: the rounded square is 824px with 100px margin.
BOX = (100, 100, 824, 824)


def squircle(ctx, x, y, w, h, n=5.0, steps=400):
    """Superellipse - close to Apple's 'continuous corner' app icon shape."""
    cx, cy, a, b = x + w / 2, y + h / 2, w / 2, h / 2
    for i in range(steps + 1):
        t = 2 * math.pi * i / steps
        ct, st = math.cos(t), math.sin(t)
        px = cx + a * math.copysign(abs(ct) ** (2 / n), ct)
        py = cy + b * math.copysign(abs(st) ** (2 / n), st)
        ctx.move_to(px, py) if i == 0 else ctx.line_to(px, py)
    ctx.close_path()


def capsule(ctx, x, y, w, h):
    r = h / 2
    ctx.new_sub_path()
    ctx.arc(x + w - r, y + r, r, -math.pi / 2, math.pi / 2)
    ctx.arc(x + r, y + r, r, math.pi / 2, 3 * math.pi / 2)
    ctx.close_path()


def rounded_rect(ctx, x, y, w, h, r):
    ctx.new_sub_path()
    ctx.arc(x + w - r, y + r, r, -math.pi / 2, 0)
    ctx.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    ctx.arc(x + r, y + h - r, r, math.pi / 2, math.pi)
    ctx.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2)
    ctx.close_path()


def soft_shadow(ctx, draw_path, offset_y, blur, alpha):
    """Cheap blurred shadow: stack of expanding translucent copies."""
    layers = 24
    for i in range(layers):
        grow = blur * (i / layers)
        ctx.save()
        ctx.translate(0, offset_y)
        draw_path(grow)
        ctx.set_source_rgba(0, 0, 0, alpha / layers)
        ctx.fill()
        ctx.restore()


def background(ctx, top, bottom):
    x, y, w, h = BOX
    soft_shadow(ctx, lambda g: squircle(ctx, x - g / 2, y - g / 2, w + g, h + g), 14, 40, 0.35)
    squircle(ctx, x, y, w, h)
    grad = cairo.LinearGradient(0, y, 0, y + h)
    grad.add_color_stop_rgb(0, *top)
    grad.add_color_stop_rgb(1, *bottom)
    ctx.set_source(grad)
    ctx.fill_preserve()
    # thin inner edge so it reads well on any wallpaper
    ctx.set_line_width(3)
    ctx.set_source_rgba(1, 1, 1, 0.12)
    ctx.stroke()


def bars(ctx, x, y_mid, heights, width, gap, colour, glow=0.0):
    for i, hgt in enumerate(heights):
        bx = x + i * (width + gap)
        if glow:
            for g in range(10, 0, -1):
                capsule_v(ctx, bx - g, y_mid - hgt / 2 - g, width + 2 * g, hgt + 2 * g)
                ctx.set_source_rgba(1, 1, 1, glow / 10 * (1 - g / 11))
                ctx.fill()
        capsule_v(ctx, bx, y_mid - hgt / 2, width, hgt)
        ctx.set_source_rgb(*colour)
        ctx.fill()


def capsule_v(ctx, x, y, w, h):
    r = w / 2
    ctx.new_sub_path()
    ctx.arc(x + r, y + r, r, math.pi, 2 * math.pi)
    ctx.arc(x + r, y + h - r, r, 0, math.pi)
    ctx.close_path()


def island(ctx, x, y, w, h, edge_alpha=0.18):
    soft_shadow(ctx, lambda g: capsule(ctx, x - g / 2, y - g / 2, w + g, h + g), 18, 50, 0.45)
    capsule(ctx, x, y, w, h)
    ctx.set_source_rgb(0, 0, 0)
    ctx.fill_preserve()
    # glassy top rim
    grad = cairo.LinearGradient(0, y, 0, y + h)
    grad.add_color_stop_rgba(0, 1, 1, 1, edge_alpha)
    grad.add_color_stop_rgba(0.5, 1, 1, 1, 0)
    ctx.set_source(grad)
    ctx.set_line_width(4)
    ctx.stroke()


def option_aluminium(ctx):
    background(ctx, (0.97, 0.97, 0.98), (0.76, 0.77, 0.79))
    w, h = 620, 190
    x, y = (S - w) / 2, 330
    island(ctx, x, y, w, h)
    # album art tile
    rounded_rect(ctx, x + 58, y + 45, 100, 100, 26)
    g = cairo.LinearGradient(0, y + 45, 0, y + 145)
    g.add_color_stop_rgb(0, 0.85, 0.85, 0.87)
    g.add_color_stop_rgb(1, 0.45, 0.45, 0.48)
    ctx.set_source(g)
    ctx.fill()
    bars(ctx, x + w - 58 - (4 * 26 + 3 * 20), y + h / 2, [70, 118, 56, 94], 26, 20, (1, 1, 1))


def option_graphite(ctx):
    background(ctx, (0.25, 0.25, 0.27), (0.06, 0.06, 0.07))
    w, h = 620, 190
    x, y = (S - w) / 2, (S - h) / 2 - 10
    island(ctx, x, y, w, h, edge_alpha=0.30)
    bars(ctx, (S - (5 * 30 + 4 * 24)) / 2, y + h / 2, [60, 112, 140, 96, 52], 30, 24, (1, 1, 1), glow=0.35)


def option_ink(ctx):
    background(ctx, (1, 1, 1), (0.90, 0.90, 0.92))
    w, h = 560, 200
    x, y = (S - w) / 2, (S - h) / 2 - 20
    island(ctx, x, y, w, h, edge_alpha=0.0)
    # camera dot on the left, bars on the right - like the island while music plays
    ctx.arc(x + 100, y + h / 2, 26, 0, 2 * math.pi)
    ctx.set_source_rgb(0.16, 0.16, 0.18)
    ctx.fill()
    bars(ctx, x + w - 90 - (4 * 26 + 3 * 18), y + h / 2, [64, 112, 80, 128], 26, 18, (1, 1, 1))


def option_notch(ctx):
    x0, y0, w0, h0 = BOX
    background(ctx, (0.96, 0.96, 0.97), (0.74, 0.75, 0.78))
    ctx.save()
    squircle(ctx, x0, y0, w0, h0)
    ctx.clip()
    # The island grows out of the top edge, exactly like the app: square top, round bottom.
    w, h, r = 640, 330, 120
    x, y = (S - w) / 2, y0 - 20
    def shape(g=0):
        ctx.new_sub_path()
        ctx.move_to(x - g / 2, y)
        ctx.line_to(x + w + g / 2, y)
        ctx.arc(x + w - r, y + h - r + g / 2, r + g / 2, 0, math.pi / 2)
        ctx.arc(x + r, y + h - r + g / 2, r + g / 2, math.pi / 2, math.pi)
        ctx.close_path()
    soft_shadow(ctx, shape, 16, 60, 0.45)
    shape()
    ctx.set_source_rgb(0, 0, 0)
    ctx.fill()
    ctx.restore()
    mid = y + 20 + (h - 20) * 0.58
    # album art tile
    rounded_rect(ctx, x + 80, mid - 62, 124, 124, 32)
    g = cairo.LinearGradient(0, mid - 62, 0, mid + 62)
    g.add_color_stop_rgb(0, 0.88, 0.88, 0.90)
    g.add_color_stop_rgb(1, 0.42, 0.42, 0.45)
    ctx.set_source(g)
    ctx.fill()
    bars(ctx, x + w - 80 - (4 * 30 + 3 * 22), mid, [80, 136, 64, 108], 30, 22, (1, 1, 1))


OPTIONS = {"notch": option_notch, "graphite": option_graphite, "ink": option_ink}

if __name__ == "__main__":
    out = sys.argv[1]
    for name, draw in OPTIONS.items():
        surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, S, S)
        ctx = cairo.Context(surface)
        draw(ctx)
        surface.write_to_png(f"{out}/icon-{name}.png")
        print("wrote", name)
