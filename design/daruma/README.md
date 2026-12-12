# Daruma badges

The Daruma on Settings › History's shelf (SPEC "Daruma", 2026-12-10). Each is the app
icon's doll (`design/app-icon/daruma-source.png`) with one word on its belly in a master
calligrapher's own hand, a colour per kind:

- red (the icon's own): done 1, 10, 100, 500, 1,000, 5,000, 10,000
- blue: a goal round (and the half-painted `goal-round-begun` for a round under way)
- green: a habit's 7, 30, 100 and 365 days
- gold, the word in deep red: 10, 100 and 365 days all done
- black: 10, 50 and 100 goal rounds in all
- purple: kept for a kind to come

`words/` holds each character as a traced path (a unit square, y up, `M x y L x y … Z`),
cut from a public-domain museum scan and traced with Vision contours; `SOURCES.md` says
where each one comes from. The images in `App/Clew/Assets.xcassets/Daruma` are made from
these by:

```sh
swift -O design/daruma/make-daruma.swift
```

It cuts the doll from the icon art, paints out the three middle belly stripes, recolours
the body for each kind (keeping the paint's shading), writes the one character in gold
(the stripes' gold) as large as fits below the face and between the stripes left on the
belly, never touching the face (user; it stops if one would), and
blanks the eyes that are not painted (the doll's left eye, the viewer's right, is
painted first).

Never use a font, or images from sites that do not allow it (ygsf.com was used only to
find which work holds a character).
