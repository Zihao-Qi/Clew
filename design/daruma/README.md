# Daruma badges

The Daruma on Settings › History's shelf (SPEC "Daruma", 2026-12-10). Each is the app
icon's doll (`design/app-icon/daruma-source.png`) with one word on its belly in a master
calligrapher's own hand, a colour per kind:

- red (the icon's own): done 1, 10, 100, 500, 1,000, 5,000, 10,000
- blue: a goal round (and the half-painted `goal-round-begun` for a round under way)
- green: a habit's 7, 30, 100 and 365 days
- gold, the word in deep red: 10, 100 and 365 days all done
- black: 10, 50 and 100 goal rounds in all
- deep purple: 1,000 distinct active days across Clew, with 趙雍’s cursive 永
- white, the word in ink, the side stripes darker: 30 and 100 days looked back (a face picked),
  省 by 歐陽詢 and by 宋高宗 (user, 2026-12-13)

`words/` holds each character as a traced path (a unit square, y up, `M x y L x y … Z`),
cut from a museum scan (public domain, or CC BY 4.0 for the National Palace Museum,
Taipei, credited in About) and traced with Vision contours; `SOURCES.md` says where each
one comes from and under which terms. The images in `App/Clew/Assets.xcassets/Daruma` are made from
these by:

```sh
swift -O design/daruma/make-daruma.swift
```

It cuts the doll from the icon art and paints out the three middle belly stripes.
For badges only (option C), the face is scaled to 92.6% width and 83.6% height, with
round eyes. Its lower edge moves from row 595 to 533 in the source, giving the word
263 px of height instead of 201 without moving its bottom edge. The icon is unchanged.

It recolours the body for each kind (keeping the paint's shading), writes the one character in gold
(the stripes' gold) as large as fits below the face and between the stripes left on the
belly, never touching the face (user; it stops if one would), and
blanks the eyes that are not painted (the doll's left eye, the viewer's right, is
painted first).

Never use a font, or images from sites that do not allow it (ygsf.com was used only to
find which work holds a character).
