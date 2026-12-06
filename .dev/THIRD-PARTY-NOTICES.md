# Third-party notices

## EFF Long Wordlist

- **Work:** EFF Long Wordlist (`eff_large_wordlist.txt`), 7776 words for five-dice diceware
- **Author:** Electronic Frontier Foundation (Joseph Bonneau), 2016
- **Source URL:** https://www.eff.org/files/2016/07/18/eff_large_wordlist.txt
- **Described at:** https://www.eff.org/dice and https://www.eff.org/deeplinks/2016/07/new-wordlists-random-passphrases
- **SHA256:** `addd35536511597a02fa0a9ff1e5284677b8883b83e986e43f15a3db996b903e`
- **Size:** 7776 lines, 108,800 bytes, LF line endings, one `ddddd<TAB>word` entry per line
- **Fetched:** 2026-12-05
- **Modifications:** none. The file is included unmodified as `eff_large_wordlist.txt`,
  and the same bytes are embedded verbatim at the end of `dw-gen.sh` (after the
  `__WORDLIST__` line) and `dw-gen.ps1` (in a single-quoted here-string, whose
  final newline the script adds back before hashing). Both scripts refuse to run
  if the embedded text does not hash to the SHA256 above.

### Licence

The brief named the licence as CC BY 3.0 US. Here is what EFF's own pages said
when they were checked on 2026-12-05:

- The dice page (https://www.eff.org/dice) has **no licence statement specific to
  the word lists**. Its only licence text is the site-wide footer link
  "Copyright (CC BY)" to https://www.eff.org/copyright.
- The copyright page (https://www.eff.org/copyright) says that original material on the
  EFF website "may be freely distributed at will under the Creative Commons
  Attribution 4.0 International License (CC-BY), unless otherwise noted". The
  licence badge on the same page links to
  https://creativecommons.org/licenses/by/3.0/us/ (CC BY 3.0 US), so the page
  contradicts itself on the version.

The word list is therefore distributed here under EFF's site-wide Creative
Commons Attribution licence: CC BY 4.0 International by the page text, or CC BY
3.0 US by the badge. Both versions allow redistribution with attribution, and
this notice gives it:

> EFF Long Wordlist, (c) 2016 Electronic Frontier Foundation, https://www.eff.org/dice,
> licensed under Creative Commons Attribution (CC BY). Used unmodified.

The dw-gen scripts themselves carry no licence header. Their owner chose that
on purpose.
