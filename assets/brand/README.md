# Asabunko brand assets

This folder holds the logo and the app icon.

## Design

A girl reads a manga. The open book hides her face up to the eyes. A red
morning sun is behind her, and a red tag on the book says 漫画 (manga). "Asa"
is the morning and "bunko" is a small paperback library in Japanese.

## Colours

| Name | Hex | Use |
| --- | --- | --- |
| Red | `#FF5866` | The sun and the tag of the mark. |
| Light red | `#EE6271` | The accent of the app in the dark form. It has a contrast of 4.5 or more on each dark surface. |
| Deep red | `#B8303F` | The accent of the app on paper, for contrast. |
| Cream | `#FBF4ED` | The lines of the girl, the book, and the word. |
| Black | `#000000` | The background of the icon. |

## Files

| File | Use |
| --- | --- |
| `logo-full.png` | The full logo with the word "asabunko", on a transparent background. The banner of the README on a dark page. |
| `logo-full.svg` | The full logo as a vector, on a transparent background. It is a clean remake of `logo-full.png`, not a trace. Use it to recolor the logo. |
| `logo-full-light.png` | The full logo on a black card. The banner of the README on a light page. |
| `logo-square.png` | The square logo with no word. It is not in use. |
| `icon-512.png` | The icon of the SideStore source. |
| `render.swift` | Makes the icons from the mark of `logo-full.png`. |
| `banner.swift` | Makes `logo-full-light.png` from `logo-full.png`. |

To recolor `logo-full.svg`, open it in a text editor. The `<style>` block at the
top has one line for each part, for example `#sun`, `#clouds`, `#label`, and
`#wordmark`. Change the `fill` of that line. To show the background, write a
color in place of `none` in the `#background` line. The word is cream, so give it a
dark color for a light page. The colors come from the pixels of
`logo-full.png`, so the red is `#F93E52`.

`App/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png` is the app
icon. It is the mark of the banner. The mark is taller than it is wide, so
it fills the width of the square, and the few rows that go out at the top
and the bottom are cut. So no bar shows at the sides. iOS rounds the corners
itself.

Make the files again in this folder:

```
swift render.swift logo-full.png
swift banner.swift
```

The first script writes `icon-1024.png` and `icon-512.png`. Copy `icon-1024.png` to
the app icon, and a copy at 600 pixels to
`App/Resources/Assets.xcassets/Mark.imageset/mark.png`.
