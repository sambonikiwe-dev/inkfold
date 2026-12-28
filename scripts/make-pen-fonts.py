#!/usr/bin/env python3
# Turns a font into the files a pen font needs: a small copy of the font, which
# places the letters, and each letter as single pen strokes through its middle.
#
# Usage: make-pen-fonts.py <font.ttf> Inkfold/PenFonts/<Name>
# Needs: pip install fonttools numpy scipy scikit-image
# Only use fonts whose licence allows changed copies inside an app, such as the
# SIL Open Font License, and put the licence beside them as <Name>-licence.txt.
import json
import sys
from collections import defaultdict
from multiprocessing import Pool

import numpy as np
from fontTools import subset
from fontTools.pens.basePen import BasePen
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from scipy.ndimage import distance_transform_edt, gaussian_filter, gaussian_filter1d, label
from skimage.draw import polygon
from skimage.morphology import skeletonize

CHARACTERS = (
    "".join(map(chr, [*range(0x20, 0x7F), *range(0xA1, 0x180)]))
    + "\u0218\u0219\u021a\u021b\u0300\u0301\u0302\u0308\u030c\u2013\u2014\u2018\u2019\u201c\u201d\u2022\u2026\u2032\u2033\u20ac"
)
FEATURES = ["calt", "liga", "clig", "ccmp", "locl", "kern", "mark", "mkmk", "rlig"]
PIXELS_PER_EM = 700
NEIGHBOURS = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]


# Collects a glyph's outline as polygons.
class Outline(BasePen):
    def __init__(self, glyphs):
        super().__init__(glyphs)
        self.contours = []

    def _moveTo(self, point):
        self.contours.append([point])

    def _lineTo(self, point):
        self.contours[-1].append(point)

    def _qCurveToOne(self, a, b):
        start = np.array(self._getCurrentPoint())
        for t in np.linspace(0, 1, 13)[1:]:
            self.contours[-1].append(tuple((1 - t) ** 2 * start + 2 * t * (1 - t) * np.array(a) + t * t * np.array(b)))

    def _curveToOne(self, a, b, c):
        start = np.array(self._getCurrentPoint())
        for t in np.linspace(0, 1, 17)[1:]:
            u = 1 - t
            self.contours[-1].append(tuple(u**3 * start + 3 * u * u * t * np.array(a) + 3 * u * t * t * np.array(b) + t**3 * np.array(c)))


def small_copy(source, target):
    font = TTFont(source)
    if "fvar" in font:
        font = instancer.instantiateVariableFont(font, {axis.axisTag: axis.defaultValue for axis in font["fvar"].axes})
    options = subset.Options()
    options.layout_features = FEATURES
    options.name_IDs = ["*"]
    options.notdef_outline = True
    options.hinting = False
    cutter = subset.Subsetter(options)
    cutter.populate(text=CHARACTERS)
    cutter.subset(font)
    font.save(target)


def filled(contours, scale, margin=12):
    shapes = [np.array(contour, float) * scale for contour in contours if len(contour) > 2]
    if not shapes:
        return None, None
    low = np.min([shape.min(0) for shape in shapes], 0) - margin
    high = np.max([shape.max(0) for shape in shapes], 0) + margin
    width, height = np.ceil(high - low).astype(int) + 1
    winding = np.zeros((height, width), int)
    for shape in shapes:
        x, y = (shape - low).T
        area = np.sum(x * np.roll(y, -1) - np.roll(x, -1) * y)
        rows, columns = polygon(y, x, winding.shape)
        inside = np.zeros(winding.shape, bool)
        inside[rows, columns] = True
        winding[inside] += 1 if area > 0 else -1
    return winding != 0, low


def length(path):
    return float(np.hypot(*np.diff(path, axis=0).T).sum()) if len(path) > 1 else 0.0


def distances(path):
    return np.r_[0, np.cumsum(np.hypot(*np.diff(path, axis=0).T))]


# The middle lines as a graph: where lines meet or end, and the pixels between.
def graph(skeleton):
    pixels = set(map(tuple, np.argwhere(skeleton)))

    def beside(pixel):
        return [(pixel[0] + a, pixel[1] + b) for a, b in NEIGHBOURS if (pixel[0] + a, pixel[1] + b) in pixels]

    degree = {pixel: len(beside(pixel)) for pixel in pixels}
    crossings = np.zeros(skeleton.shape, bool)
    for pixel, count in degree.items():
        crossings[pixel] = count > 2
    labels, count = label(crossings, np.ones((3, 3)))
    nodes = {number: np.argwhere(labels == number).mean(0) for number in range(1, count + 1)}
    ends = {}
    for pixel, near in degree.items():
        if near <= 1:
            ends[pixel] = len(nodes) + 1
            nodes[ends[pixel]] = np.array(pixel, float)
    edges = []
    seen = set()

    def walk(start, node, first):
        path = [start, first]
        while True:
            pixel = path[-1]
            if pixel in ends:
                return path, ends[pixel]
            if labels[pixel]:
                return path, labels[pixel]
            seen.add(pixel)
            onward = [other for other in beside(pixel) if other not in path[-4:]]
            meeting = [other for other in onward if labels[other] and not (labels[other] == node and len(path) < 4)]
            if not onward:
                return path, None
            path.append((meeting or onward)[0])

    for pixel in degree:
        node = labels[pixel] or ends.get(pixel)
        for other in beside(pixel) if node else []:
            if labels[other] or other in seen:
                continue
            if other in ends:
                seen.add(other)
                edges.append([node, ends[other], np.array([pixel, other], float)])
                continue
            path, end = walk(pixel, node, other)
            if end is not None:
                edges.append([node, end, np.array(path, float)])

    rings = {pixel for pixel in pixels if pixel not in seen and degree[pixel] == 2 and not labels[pixel]}
    while rings:
        path = [rings.pop()]
        while True:
            onward = [other for other in beside(path[-1]) if other in rings]
            if not onward:
                break
            rings.discard(onward[0])
            path.append(onward[0])
        if len(path) > 20:
            node = len(nodes) + 1
            nodes[node] = np.array(path[0], float)
            edges.append([node, node, np.array(path + path[:1], float)])
    edges += [[node, node, np.array([pixel], float)] for pixel, node in ends.items() if degree[pixel] == 0]
    return nodes, edges


def lines_at(edges):
    at = defaultdict(list)
    for index, (a, b, _) in enumerate(edges):
        at[a].append((index, 0))
        at[b].append((index, 1))
    return at


def leaving(edge, end):
    return edge[2] if end == 0 else edge[2][::-1]


# Joins two lines that meet with nothing else there.
def joined(edges):
    while True:
        pair = next(((node, at) for node, at in lines_at(edges).items() if len(at) == 2 and at[0][0] != at[1][0]), None)
        if pair is None:
            return edges
        (i, a), (j, b) = pair[1]
        merged = [edges[i][1 - a], edges[j][1 - b], np.vstack([leaving(edges[i], a)[::-1], leaving(edges[j], b)])]
        edges = [edge for index, edge in enumerate(edges) if index not in (i, j)] + [merged]


# Drops the short spurs a middle line grows at corners, then pulls together
# crossings that sit within a pen's width of each other.
def cleaned(nodes, edges, width):
    edges = joined(edges)
    for _ in range(3):
        at = lines_at(edges)
        kept = [edge for edge in edges if length(edge[2]) >= 0.75 * width or (len(at[edge[0]]) == 1) == (len(at[edge[1]]) == 1)]
        if len(kept) == len(edges):
            break
        edges = joined(kept)
    while True:
        at = lines_at(edges)
        short = next((edge for edge in edges if edge[0] != edge[1] and len(at[edge[0]]) > 2 and len(at[edge[1]]) > 2 and length(edge[2]) < 0.9 * width), None)
        if short is None:
            return nodes, edges
        a, b = short[0], short[1]
        nodes[a] = (nodes[a] + nodes[b]) / 2
        edges = [[a if x == b else x, a if y == b else y, path] for x, y, path in edges if path is not short[2]]


# The direction a line leaves a crossing in, measured clear of the crossing.
def heading(edge, end, width):
    path = leaving(edge, end)
    along = distances(path)
    near = min(np.searchsorted(along, 0.5 * width), len(path) - 1)
    far = min(np.searchsorted(along, 1.3 * width), len(path) - 1)
    step = path[far] - path[near if far != near else 0]
    size = np.hypot(*step)
    return step / size if size else step


# Follows the lines the way a pen would, straight on through each crossing.
def pen_paths(nodes, edges, width):
    at = lines_at(edges)
    onward = {}
    for ends in at.values():
        pairs = []
        for index, a in enumerate(ends):
            for b in ends[index + 1:]:
                if a[0] == b[0] and len(ends) > 2 and length(edges[a[0]][2]) < 3 * width:
                    continue
                pairs.append((float(np.dot(heading(edges[a[0]], a[1], width), heading(edges[b[0]], b[1], width))), a, b))
        for turn, a, b in sorted(pairs, key=lambda pair: pair[0]):
            if turn <= -0.35 and a not in onward and b not in onward:
                onward[a], onward[b] = b, a
    starts = [(index, end) for index in range(len(edges)) for end in (0, 1) if (index, end) not in onward]
    done = set()
    paths = []
    for place in starts + [(index, 0) for index in range(len(edges))]:
        pieces = []
        while place is not None and place[0] not in done:
            index, end = place
            done.add(index)
            first, last = edges[index][end], edges[index][1 - end]
            path = leaving(edges[index], end)
            along = distances(path)
            clear = (along >= (0.55 * width if len(at[first]) > 2 else 0)) & (along <= along[-1] - (0.55 * width if len(at[last]) > 2 else 0))
            pieces.append(np.vstack([nodes[first][None], path[clear], nodes[last][None]]))
            place = onward.get((index, 1 - end))
        if pieces:
            paths.append(np.vstack(pieces))
    return paths


def smoothed(path, width, step=2.0):
    path = path[np.r_[True, np.hypot(*np.diff(path, axis=0).T) > 1e-6]]
    if len(path) < 2:
        return path
    along = distances(path)
    count = max(int(along[-1] / step), 2)
    places = np.linspace(0, along[-1], count)
    even = np.c_[np.interp(places, along, path[:, 0]), np.interp(places, along, path[:, 1])]
    if count <= 4:
        return even
    spread = 0.32 * width / step
    reach = int(4 * spread) + 2
    before = 2 * even[0] - even[1:reach + 1][::-1]
    after = 2 * even[-1] - even[-reach - 1:-1][::-1]
    return gaussian_filter1d(np.vstack([before, even, after]), spread, axis=0)[len(before):len(before) + count]


# A middle line stops short of the end of its shape, so this takes it further.
def reaching_ends(path, depth, radius):
    def at(point):
        return tuple(np.clip(np.round(point).astype(int), 0, np.array(depth.shape) - 1))

    for end in (0, -1):
        inner = path[min(8, len(path) - 1)] if end == 0 else path[-1 - min(8, len(path) - 1)]
        step = path[end] - inner
        size = np.hypot(*step)
        if size:
            tip = path[end] + step / size * depth[at(path[end])] * 0.6
            if depth[at(tip)] < 0.75 * radius:
                path = np.vstack([tip, path]) if end == 0 else np.vstack([path, tip])
    return path


def simplified(path, tolerance):
    keep = np.zeros(len(path), bool)
    keep[[0, -1]] = True
    waiting = [(0, len(path) - 1)]
    while waiting:
        a, b = waiting.pop()
        if b - a < 2:
            continue
        step = path[b] - path[a]
        size = np.hypot(*step)
        rest = path[a + 1:b] - path[a]
        off = np.abs(step[0] * rest[:, 1] - step[1] * rest[:, 0]) / size if size > 1e-6 else np.hypot(*rest.T)
        worst = int(off.argmax())
        if off[worst] > tolerance:
            keep[a + 1 + worst] = True
            waiting += [(a, a + 1 + worst), (a + 1 + worst, b)]
    return path[keep]


# Left to right, or top to bottom when a stroke is steeper than it is wide.
def in_writing_order(path, width):
    across, up = path[-1] - path[0]
    if abs(across) > 0.6 * abs(up):
        return path[::-1] if across < 0 and np.hypot(across, up) > width else path
    return path[::-1] if up > 0 else path


def pen_strokes(contours, em):
    mask, low = filled(contours, PIXELS_PER_EM / em)
    if mask is None:
        return []
    depth = distance_transform_edt(mask)
    skeleton = skeletonize(gaussian_filter(mask.astype(float), 1.5) > 0.5)
    radius = float(np.median(depth[skeleton]))
    width = 2 * radius
    strokes = []
    for path in pen_paths(*cleaned(*graph(skeleton), width), width):
        path = smoothed(path, width)
        if len(path) > 4:
            path = reaching_ends(path, depth, radius)
        points = np.c_[path[:, 1] + low[0], path[:, 0] + low[1]] * em / PIXELS_PER_EM
        strokes.append(in_writing_order(points, width * em / PIXELS_PER_EM))
    return sorted(strokes, key=lambda stroke: stroke[:, 0].min())


def open_font(path):
    global font, glyphs
    font = TTFont(path)
    glyphs = font.getGlyphSet()


def outline(name):
    pen = Outline(glyphs)
    glyphs[name].draw(pen)
    return pen.contours


def numbers(index):
    em = font["head"].unitsPerEm
    strokes = pen_strokes(outline(font.getGlyphOrder()[index]), em)
    return index, [[int(round(value)) for point in simplified(stroke, 0.0016 * em) for value in point] for stroke in strokes]


def main():
    source, target = sys.argv[1:3]
    small_copy(source, target + ".ttf")
    open_font(target + ".ttf")
    with Pool(initializer=open_font, initargs=(target + ".ttf",)) as pool:
        found = pool.map(numbers, range(1, len(font.getGlyphOrder())), chunksize=8)
    top = max(point[1] for contour in outline(font.getBestCmap()[ord("x")]) for point in contour)
    data = {"unitsPerEm": font["head"].unitsPerEm, "xHeight": round(top), "glyphs": {str(index): strokes for index, strokes in found if strokes}}
    with open(target + ".json", "w") as file:
        json.dump(data, file, separators=(",", ":"))
    print(f"{target}: {len(data['glyphs'])} letters")


if __name__ == "__main__":
    main()
