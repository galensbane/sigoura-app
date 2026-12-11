import 'package:flutter/foundation.dart';

/// Offline licence notices for data and fonts that the App bundles directly
/// and that Flutter's generated `NOTICES` file does not already cover.
///
/// Package and SDK licences (Flutter, Dart, intl, punycoder, unorm_dart and
/// others) come from the build-generated `NOTICES` asset and need no entry
/// here. All entries appear on Flutter's standard [LicensePage], which works
/// offline.
///
/// Sources:
/// - Public Suffix List: the MPL-2.0 header and the `VERSION` / `COMMIT`
///   lines of the bundled, unmodified `assets/engine/public_suffix_list.dat`.
/// - Unicode confusables: upstream `confusables.txt` (Version 18.0.0,
///   "© 2026 Unicode®, Inc."), matching the SHA-256 pinned in
///   `DATASETS_MANIFEST.json`, and the Unicode License v3 text published at
///   https://www.unicode.org/license.txt.
/// - Material Icons font: `MaterialIcons_LICENSE.txt` (Creative Commons
///   Attribution 4.0 International) shipped beside the font in the Flutter
///   SDK `material_fonts` artifacts.
void registerBundledThirdPartyLicenses() {
  if (_registered) {
    return;
  }
  _registered = true;
  LicenseRegistry.addLicense(_bundledLicenses);
}

bool _registered = false;

Stream<LicenseEntry> _bundledLicenses() {
  return Stream<LicenseEntry>.fromIterable(<LicenseEntry>[
    const LicenseEntryWithLineBreaks(<String>[
      'Public Suffix List',
    ], kPublicSuffixListNotice),
    const LicenseEntryWithLineBreaks(<String>[
      'Unicode confusables (UTS #39)',
    ], kUnicodeConfusablesNotice),
    const LicenseEntryWithLineBreaks(<String>[
      'Material Icons font',
    ], kMaterialIconsNotice),
  ]);
}

/// Notice for the bundled, unmodified Public Suffix List snapshot.
const String kPublicSuffixListNotice =
    'This Source Code Form is subject to the terms of the Mozilla Public '
    'License, v. 2.0. If a copy of the MPL was not distributed with this '
    'file, You can obtain one at https://mozilla.org/MPL/2.0/.\n\n'
    'The App includes the Public Suffix List data file unmodified, in its '
    'source form, with this header preserved.\n\n'
    'Snapshot: VERSION 2026-11-25_10-02-46_UTC, '
    'COMMIT 8727c5c7a529cca5c232adc45acc7b7e26742b57.\n'
    'Source: https://publicsuffix.org/list/public_suffix_list.dat';

/// Notice for the data derived from Unicode UTS #39 `confusables.txt`.
const String kUnicodeConfusablesNotice =
    'The App includes data derived from confusables.txt, Unicode Security '
    'Mechanisms for UTS #39, Version 18.0.0. © 2026 Unicode®, Inc. Unicode '
    'and the Unicode Logo are registered trademarks of Unicode, Inc. in the '
    'U.S. and other countries.\n'
    'Source: https://www.unicode.org/Public/security/latest/confusables.txt\n\n'
    '''UNICODE LICENSE V3

COPYRIGHT AND PERMISSION NOTICE

Copyright © 1991-2026 Unicode, Inc.

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.''';

/// Notice for the Material Icons font supplied by the Flutter SDK.
const String kMaterialIconsNotice =
    'Material Icons font (MaterialIcons-Regular.otf) by Google, supplied with '
    'the Flutter SDK. Licensed under the Creative Commons Attribution 4.0 '
    'International Public License: '
    'https://creativecommons.org/licenses/by/4.0/legalcode\n\n'
    'Release builds may include only the icons the App uses (font subsetting). '
    'No other changes are made.';
