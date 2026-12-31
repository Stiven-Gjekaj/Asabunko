# Asabunko brand assets

This folder holds the logo and the app icon.

## Design

A girl reads a manga. The open book hides her face up to the eyes. A red
morning sun is behind her, and a red tag on the book says 漫画 (manga). "Asa"
is the morning and "bunko" is a small paperback library in Japanese.

## Colours

| Name | Hex | Use |
| --- | --- | --- |
| Red | `#F93E52` | The sun and the tag of the mark. |
| Light red | `#EE6271` | The accent of the app in the dark form. It has a contrast of 4.5 or more on each dark surface. |
| Deep red | `#B8303F` | The accent of the app on paper, for contrast. |
| Cream | `#F8EFE7` | The lines of the girl, the book, and the word. |
| Black | `#000000` | The background of the icon. |

## Files

| File | Use |
| --- | --- |
| `logo-full.svg` | The full logo with the word "asabunko", on a transparent background. It is the source of the other files. The banner of the README on a dark page. |
| `logo-full-light.svg` | The full logo with a black word and a thin black line around the mark, on a transparent background. The banner of the README on a light page. |
| `logo-full.png` | The full logo as an image. |
| `logo-full-light.png` | The logo for a light page, as an image. |
| `icon-512.png` | The icon of the SideStore source. |
| `render.swift` | Makes the other files, the app icon, and the mark of the empty shelf. |
| `logo-square.png` | An older square logo with no word. It is not in use, and the script does not make it. |

To change a color, open `logo-full.svg` in a text editor. The `<style>` block at
the top has one line for each part, for example `#sun`, `#clouds`, `#label`, and
`#wordmark`. Change the `fill` of that line. To show the background, write a
color in place of `none` in the `#background` line. The script makes the
word black in the files for a light page.

Then make the files again in this folder. The script needs macOS:

```
swift render.swift
```

The script also writes these two images in `App/Resources/Assets.xcassets`:

- `AppIcon.appiconset/icon-1024.png` is the app icon. The mark fills the width
  of the square, and the few rows that go out at the top and the bottom are
  cut. So no bar shows at the sides. The image is a full square with no alpha
  channel. iOS rounds the corners itself.
- `Mark.imageset/mark.png` is the same image at 600 pixels, for the empty shelf.
