# Roboto test-font fixture (test only)

Real-font layout tests (`app/test/real_font_layout_support.dart`) load these
files. The default widget-test font draws every glyph one em wide, which
overstates text width and hides real above-the-fold behaviour. The files are
**not** application assets: `app/pubspec.yaml` lists its assets explicitly, and
nothing under `app/test/` is bundled into the app.

## Provenance

Byte-identical copies from the Material fonts artifact of the pinned Flutter
SDK 3.41.4. The archive is
`flutter_infra_release/flutter/fonts/3012db47f3130e62f7cc0beabff968a33cbec8d8/fonts.zip`,
as named in `bin/internal/material_fonts.version`, and the SDK extracts it to
`bin/cache/artifacts/material_fonts/`. A clean SDK cannot be relied on to
contain that cache directory: a CI run that restored a cached SDK found no
`roboto-regular.ttf`. The tests therefore read this fixture instead.

| File | SHA-256 |
| :--- | :--- |
| `roboto-regular.ttf` | `79e851404657dac2106b3d22ad256d47824a9a5765458edb72c9102a45816d95` |
| `roboto-medium.ttf` | `f205cc511821ea56078a105557fcea6253129404d411c997e1866fbd006abb68` |
| `roboto-bold.ttf` | `7d0b991ee3e0be7af01ad7ea8cd2beea6c00a25e679a0226b6737f079aafff86` |
| `LICENSE.txt` (LF) | `cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30` |

## Licence

Roboto is licensed under the Apache License, Version 2.0. `LICENSE.txt` is the
licence file supplied with the fonts (`roboto_license.txt`). Its text is
identical to the repository's `LICENSE`. The fonts come with no NOTICE file.
