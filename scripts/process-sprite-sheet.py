#!/usr/bin/env python3
"""把 AI 生成的「白底黑剪影」横排精灵图整理成菜单栏可用的透明雪碧图。

用法:
    python3 scripts/process-sprite-sheet.py <raw.png> <out.png> <帧数> [--height 77]

处理步骤:
1. 亮度 → alpha（黑=不透明，白=透明），颜色统一为纯黑，保留抗锯齿边缘；
2. 按连通域分帧（而不是按空白列）：AI 图里相邻两帧常在水平方向交叠
   （前一帧的后腿伸到后一帧的尾巴下面），按列切会把两帧切成一帧。
   - 面积过小的连通块视为噪点丢弃；
   - 水平方向大幅重叠的块合并（如栏架与人、眼睛高光造成的碎块）；
   - 仍多于帧数时，把最小的组并入中心最近的邻组，直到等于帧数；
3. 每帧只取属于自己的像素，按公共上下边界裁切、水平居中放入等宽格子，
   统一缩放到目标高度。

输出为等宽帧，可直接在 StatusAnimal.swift 里用
`Sheet(name:frameWidth:frameHeight:count:)` 声明，脚本会打印对应参数。
"""
import argparse
import sys
from collections import deque

import numpy as np
from PIL import Image


def to_alpha(img: Image.Image) -> np.ndarray:
    arr = np.asarray(img.convert("RGBA")).astype(np.float32)
    lum = 0.299 * arr[..., 0] + 0.587 * arr[..., 1] + 0.114 * arr[..., 2]
    a0 = arr[..., 3] / 255.0
    lum = lum * a0 + 255 * (1 - a0)  # 原图若带透明，先合成到白底
    lo, hi = 70.0, 190.0
    return np.clip((hi - lum) / (hi - lo), 0, 1)


def label(mask: np.ndarray):
    """8 邻域连通域标记（纯 numpy + BFS，不依赖 scipy）。"""
    h, w = mask.shape
    labels = np.zeros((h, w), dtype=np.int32)
    n = 0
    ys, xs = np.nonzero(mask)
    for y0, x0 in zip(ys, xs):
        if labels[y0, x0]:
            continue
        n += 1
        labels[y0, x0] = n
        q = deque([(y0, x0)])
        while q:
            y, x = q.popleft()
            for dy in (-1, 0, 1):
                ny = y + dy
                if ny < 0 or ny >= h:
                    continue
                for dx in (-1, 0, 1):
                    nx = x + dx
                    if 0 <= nx < w and mask[ny, nx] and not labels[ny, nx]:
                        labels[ny, nx] = n
                        q.append((ny, nx))
    return labels, n


def segment(alpha: np.ndarray, count: int):
    """返回 count 个布尔掩码（原图尺寸），按从左到右排序。"""
    # 在缩小图上标记以提速，再放大回原尺寸
    f = max(1, int(round(max(alpha.shape) / 700)))
    small = alpha[::f, ::f] > 0.35
    labels, n = label(small)
    if n == 0:
        raise SystemExit("图里没有内容")
    areas = np.bincount(labels.ravel())[1:]
    min_area = max(4, areas.max() * 0.004)
    groups = []
    for i in range(1, n + 1):
        if areas[i - 1] < min_area:
            continue
        ys, xs = np.nonzero(labels == i)
        groups.append({"ids": {i}, "x0": xs.min(), "x1": xs.max(), "area": len(xs)})

    def overlap(a, b):
        inter = min(a["x1"], b["x1"]) - max(a["x0"], b["x0"])
        return inter / max(1, min(a["x1"] - a["x0"], b["x1"] - b["x0"]))

    def merge(a, b):
        return {"ids": a["ids"] | b["ids"], "x0": min(a["x0"], b["x0"]),
                "x1": max(a["x1"], b["x1"]), "area": a["area"] + b["area"]}

    changed = True
    while changed and len(groups) > count:
        changed = False
        for i in range(len(groups)):
            for j in range(i + 1, len(groups)):
                if overlap(groups[i], groups[j]) > 0.6:
                    groups[i] = merge(groups[i], groups[j])
                    del groups[j]
                    changed = True
                    break
            if changed:
                break
    while len(groups) > count:
        groups.sort(key=lambda g: (g["x0"] + g["x1"]) / 2)
        k = min(range(len(groups)), key=lambda i: groups[i]["area"])
        c = (groups[k]["x0"] + groups[k]["x1"]) / 2
        nb = [i for i in (k - 1, k + 1) if 0 <= i < len(groups)]
        j = min(nb, key=lambda i: abs((groups[i]["x0"] + groups[i]["x1"]) / 2 - c))
        groups[min(j, k)] = merge(groups[j], groups[k])
        del groups[max(j, k)]
    if len(groups) < count:
        raise SystemExit(f"只分出 {len(groups)} 帧，少于期望的 {count} 帧")
    groups.sort(key=lambda g: (g["x0"] + g["x1"]) / 2)

    masks = []
    for g in groups:
        m = np.isin(labels, list(g["ids"]))
        # 放大回原尺寸并外扩几像素，把抗锯齿边缘包进来
        big = np.kron(m, np.ones((f, f), dtype=bool))[: alpha.shape[0], : alpha.shape[1]]
        pad = np.zeros(alpha.shape, dtype=bool)
        pad[: big.shape[0], : big.shape[1]] = big
        img = Image.fromarray((pad * 255).astype(np.uint8))
        from PIL import ImageFilter
        img = img.filter(ImageFilter.MaxFilter(2 * f + 3))
        masks.append(np.asarray(img) > 0)
    return masks


def main():
    p = argparse.ArgumentParser()
    p.add_argument("src")
    p.add_argument("dst")
    p.add_argument("count", type=int)
    p.add_argument("--height", type=int, default=77)
    p.add_argument("--pad", type=float, default=0.06, help="帧左右留白比例")
    args = p.parse_args()

    alpha = to_alpha(Image.open(args.src))
    masks = segment(alpha, args.count)
    frames = [alpha * m for m in masks]

    union = np.zeros(alpha.shape, dtype=bool)
    for fr in frames:
        union |= fr > 0.15
    ys = np.nonzero(union.any(axis=1))[0]
    top, bottom = ys[0], ys[-1] + 1

    crops = []
    for fr in frames:
        sub = fr[top:bottom]
        c = np.nonzero((sub > 0.15).any(axis=0))[0]
        crops.append(sub[:, c[0]: c[-1] + 1])

    content_h = bottom - top
    max_w = max(c.shape[1] for c in crops)
    scale = args.height * 0.94 / content_h  # 上下留一点边
    out_cell_w = int(round(max_w * (1 + 2 * args.pad) * scale))
    out_h = args.height

    sheet = Image.new("RGBA", (out_cell_w * args.count, out_h), (0, 0, 0, 0))
    for i, c in enumerate(crops):
        nw = max(1, int(round(c.shape[1] * scale)))
        nh = max(1, int(round(c.shape[0] * scale)))
        a = Image.fromarray((c * 255).astype(np.uint8)).resize((nw, nh), Image.LANCZOS)
        frame = Image.new("RGBA", (nw, nh), (0, 0, 0, 0))
        frame.putalpha(a)
        sheet.alpha_composite(frame, (i * out_cell_w + (out_cell_w - nw) // 2, (out_h - nh) // 2))
    sheet.save(args.dst)
    print(f"{args.dst}: frameWidth={out_cell_w} frameHeight={out_h} count={args.count} "
          f"size={sheet.width}x{sheet.height}")


if __name__ == "__main__":
    sys.exit(main())
