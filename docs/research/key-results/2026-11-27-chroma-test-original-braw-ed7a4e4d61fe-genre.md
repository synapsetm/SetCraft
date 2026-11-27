# Key-Messung: chroma, Set `test-original`

- Datum: 2026-11-27
- Analyzer: `chroma` (Konfiguration `braw-ed7a4e4d61fe`)
- Parameter: Profil braw, cosine, Oktav-Gewichte 0.3/1.2/1.2/1/1/0.8, p = 0.8, 6 Oktaven ab MIDI 24, FFT 16384/4096, Tiefpass 2100 Hz, Ziel-Rate 4410 Hz
- Referenz: `docs/research/key-datasets/reference.json`
- Tracks: 604, ohne Ergebnis: 0 (davon Fehler: 0)

**MIREX-Score: 66.7**

| Beziehung | Anzahl | Anteil |
|---|---:|---:|
| Exakt | 346 | 57.3 % |
| Quinte (Dominante) | 51 | 8.4 % |
| Quarte (Subdominante) | 29 | 4.8 % |
| Paralleltonart (relativ) | 40 | 6.6 % |
| Gleichnamig (parallel) | 24 | 4.0 % |
| Falsch | 114 | 18.9 % |

Camelot-inkompatible Fehler (gleichnamig + falsch): **22.8 %**

Laufzeit pro Track (inkl. Dekodieren, 10 parallel): Median 0.27 s, P90 0.28 s.

## Nach Genre (nur Gruppen ab 20 Tracks)

| Genre | n | MIREX | Exakt | Camelot-inkompatibel |
|---|---:|---:|---:|---:|
| progressive house | 88 | 67.0 | 56.8 % | 18.2 % |
| tech house | 81 | 63.8 | 55.6 % | 30.9 % |
| deep house | 77 | 79.2 | 71.4 % | 13.0 % |
| trance | 58 | 59.0 | 41.4 % | 17.2 % |
| electro house | 51 | 76.9 | 68.6 % | 11.8 % |
| house | 47 | 64.9 | 53.2 % | 23.4 % |
| drum and bass | 38 | 53.2 | 47.4 % | 42.1 % |
| techno | 34 | 61.5 | 52.9 % | 32.4 % |
| dubstep | 22 | 57.3 | 40.9 % | 22.7 % |
| electronica | 20 | 64.0 | 55.0 % | 25.0 % |

## Fehltreffer (258)

| Track | Label | erwartet | erkannt | Beziehung |
|---|---|---|---|---|
| gsk-1004923 | C minor | 5A | 4A | fourth |
| gsk-1009960 | Eb minor | 2A | 9A | other |
| gsk-1026478 | F minor | 4A | 2A | other |
| gsk-1034795 | B minor | 10A | 12A | other |
| gsk-1037507 | G major | 9B | 10B | fifth |
| gsk-1041574 | Ab major | 4B | 5A | other |
| gsk-1043194 | Db minor | 12A | 9A | other |
| gsk-1052744 | G minor | 6A | 9A | other |
| gsk-1092676 | F minor | 4A | 4B | relative |
| gsk-1140027 | Db minor | 12A | 6A | other |
| gsk-1161234 | C major | 8B | 5A | parallel |
| gsk-1178656 | C minor | 5A | 6A | fifth |
| gsk-1198688 | D minor | 7A | 8A | fifth |
| gsk-1206025 | A minor | 8A | 5A | other |
| gsk-1234669 | G minor | 6A | 10A | other |
| gsk-1234670 | F minor | 4A | 5A | fifth |
| gsk-1234748 | G minor | 6A | 6B | relative |
| gsk-1234749 | Bb major | 6B | 7B | fifth |
| gsk-1234750 | D minor | 7A | 8A | fifth |
| gsk-1234751 | Bb major | 6B | 4A | other |
| gsk-1234752 | B minor | 10A | 10B | relative |
| gsk-1257593 | B minor | 10A | 8A | other |
| gsk-1316308 | G major | 9B | 5A | other |
| gsk-1353830 | D minor | 7A | 8A | fifth |
| gsk-1356281 | Eb major | 5B | 2A | parallel |
| gsk-1389887 | Ab minor | 1A | 8A | other |
| gsk-1442809 | Db minor | 12A | 12B | relative |
| gsk-1568217 | F major | 7B | 8A | other |
| gsk-1574723 | D minor | 7A | 4A | other |
| gsk-1626779 | Bb minor | 3A | 5A | other |
| gsk-1650934 | F minor | 4A | 1A | other |
| gsk-1652412 | D minor | 7A | 2A | other |
| gsk-1669939 | E major | 12B | 9A | parallel |
| gsk-1673811 | D major | 10B | 7A | parallel |
| gsk-1678455 | Gb minor | 11A | 3A | other |
| gsk-1681077 | Ab minor | 1A | 4A | other |
| gsk-1681085 | F major | 7B | 10A | other |
| gsk-1725800 | G minor | 6A | 10A | other |
| gsk-1771576 | C minor | 5A | 6A | fifth |
| gsk-1787061 | Gb minor | 11A | 10A | fourth |
| gsk-1792026 | D minor | 7A | 10A | other |
| gsk-1792506 | D minor | 7A | 6A | fourth |
| gsk-1796518 | Db minor | 12A | 5A | other |
| gsk-1822087 | B minor | 10A | 3A | other |
| gsk-1822502 | D minor | 7A | 6A | fourth |
| gsk-1850984 | A minor | 8A | 9A | fifth |
| gsk-1856889 | Gb minor | 11A | 5A | other |
| gsk-1904501 | C minor | 5A | 7A | other |
| gsk-1948785 | E minor | 9A | 8A | fourth |
| gsk-1949099 | E minor | 9A | 10A | fifth |
| gsk-1960032 | C minor | 5A | 6A | fifth |
| gsk-1964905 | A minor | 8A | 4A | other |
| gsk-1978917 | D minor | 7A | 12A | other |
| gsk-1982269 | A minor | 8A | 7A | fourth |
| gsk-1990297 | A minor | 8A | 5A | other |
| gsk-2006103 | Db minor | 12A | 1A | fifth |
| gsk-2007977 | Db minor | 12A | 1A | fifth |
| gsk-2026524 | Eb minor | 2A | 2B | relative |
| gsk-203493 | G minor | 6A | 7A | fifth |
| gsk-2046342 | E minor | 9A | 3A | other |
| gsk-2047796 | D minor | 7A | 8B | other |
| gsk-2049680 | F minor | 4A | 4B | relative |
| gsk-2054968 | C major | 8B | 5A | parallel |
| gsk-2059625 | Gb minor | 11A | 4A | other |
| gsk-208158 | E minor | 9A | 10B | other |
| gsk-2081732 | E minor | 9A | 4A | other |
| gsk-209206 | G major | 9B | 8A | other |
| gsk-2435861 | C minor | 5A | 6A | fifth |
| gsk-2436729 | C minor | 5A | 6A | fifth |
| gsk-2666332 | A major | 11B | 10A | other |
| gsk-2667501 | B minor | 10A | 9A | fourth |
| gsk-2673254 | D minor | 7A | 10A | other |
| gsk-2676506 | C minor | 5A | 4A | fourth |
| gsk-2725284 | G minor | 6A | 1A | other |
| gsk-2725286 | G minor | 6A | 3A | other |
| gsk-272788 | Bb major | 6B | 3A | parallel |
| gsk-2760321 | C major | 8B | 3A | other |
| gsk-2996293 | D major | 10B | 9A | other |
| gsk-3014118 | E minor | 9A | 10A | fifth |
| gsk-3024384 | A minor | 8A | 9A | fifth |
| gsk-3069201 | C major | 8B | 6A | other |
| gsk-3076768 | A major | 11B | 8A | parallel |
| gsk-3116329 | G minor | 6A | 8A | other |
| gsk-3129757 | Db minor | 12A | 11A | fourth |
| gsk-3150078 | D major | 10B | 11A | other |
| gsk-3151513 | D minor | 7A | 4A | other |
| gsk-3165770 | E minor | 9A | 10A | fifth |
| gsk-3172588 | B minor | 10A | 12A | other |
| gsk-3178147 | A minor | 8A | 12A | other |
| gsk-3178155 | A minor | 8A | 4A | other |
| gsk-3211733 | D minor | 7A | 4A | other |
| gsk-3229038 | Eb major | 5B | 5A | relative |
| gsk-3233653 | F major | 7B | 6A | other |
| gsk-3250632 | F minor | 4A | 3A | fourth |
| gsk-3257231 | E minor | 9A | 9B | relative |
| gsk-3262951 | C minor | 5A | 5B | relative |
| gsk-3270413 | A minor | 8A | 9B | other |
| gsk-3274260 | D minor | 7A | 8A | fifth |
| gsk-3284384 | A minor | 8A | 1B | other |
| gsk-3302451 | B minor | 10A | 10B | relative |
| gsk-3313070 | B minor | 10A | 10B | relative |
| gsk-3313145 | E major | 12B | 12A | relative |
| gsk-3317232 | C minor | 5A | 6A | fifth |
| gsk-3317417 | G minor | 6A | 6B | relative |
| gsk-3319290 | F major | 7B | 4A | parallel |
| gsk-3319589 | Gb minor | 11A | 9A | other |
| gsk-3334441 | G minor | 6A | 6B | relative |
| gsk-3334471 | Gb minor | 11A | 1A | other |
| gsk-3344291 | D minor | 7A | 3A | other |
| gsk-3345479 | D minor | 7A | 8A | fifth |
| gsk-3349967 | Eb minor | 2A | 1A | fourth |
| gsk-3354212 | Gb major | 2B | 3A | other |
| gsk-3356535 | F minor | 4A | 8A | other |
| gsk-3361909 | Eb major | 5B | 2A | parallel |
| gsk-3363602 | B minor | 10A | 7A | other |
| gsk-3364661 | A major | 11B | 12B | fifth |
| gsk-3367551 | Db minor | 12A | 12B | relative |
| gsk-3367553 | Db minor | 12A | 12B | relative |
| gsk-3367555 | Eb minor | 2A | 6B | other |
| gsk-3372108 | Eb minor | 2A | 3A | fifth |
| gsk-3379400 | C minor | 5A | 5B | relative |
| gsk-3389317 | A minor | 8A | 9A | fifth |
| gsk-3397932 | B minor | 10A | 8A | other |
| gsk-3400782 | F minor | 4A | 10A | other |
| gsk-3402886 | Gb major | 2B | 11A | parallel |
| gsk-3415063 | G minor | 6A | 6B | relative |
| gsk-3426285 | Eb minor | 2A | 3A | fifth |
| gsk-3432247 | E minor | 9A | 9B | relative |
| gsk-3467773 | Bb minor | 3A | 3B | relative |
| gsk-3517044 | F minor | 4A | 4B | relative |
| gsk-3518768 | Eb major | 5B | 5A | relative |
| gsk-3519499 | G minor | 6A | 2A | other |
| gsk-3526370 | G minor | 6A | 6B | relative |
| gsk-3533740 | B minor | 10A | 9A | fourth |
| gsk-3542099 | F minor | 4A | 3A | fourth |
| gsk-3568459 | G major | 9B | 10A | other |
| gsk-3568465 | A minor | 8A | 10A | other |
| gsk-3574815 | A minor | 8A | 9A | fifth |
| gsk-3590070 | Gb minor | 11A | 11B | relative |
| gsk-3596904 | A major | 11B | 1A | other |
| gsk-3602280 | G minor | 6A | 4A | other |
| gsk-3625299 | G minor | 6A | 6B | relative |
| gsk-3628628 | B major | 1B | 10A | parallel |
| gsk-3633852 | B minor | 10A | 8A | other |
| gsk-3638836 | F major | 7B | 4A | parallel |
| gsk-3668409 | E minor | 9A | 10A | fifth |
| gsk-3681890 | C major | 8B | 9B | fifth |
| gsk-3701975 | F major | 7B | 8A | other |
| gsk-3740062 | F minor | 4A | 4B | relative |
| gsk-3753635 | F major | 7B | 5A | other |
| gsk-3757006 | Eb major | 5B | 4A | other |
| gsk-3789116 | E minor | 9A | 10A | fifth |
| gsk-3833050 | Db major | 3B | 12A | parallel |
| gsk-3841927 | C minor | 5A | 3A | other |
| gsk-3914630 | Gb major | 2B | 11A | parallel |
| gsk-3949799 | A major | 11B | 7B | other |
| gsk-3954078 | A minor | 8A | 9B | other |
| gsk-3958396 | A major | 11B | 8B | other |
| gsk-3958397 | A minor | 8A | 8B | relative |
| gsk-3958398 | G minor | 6A | 6B | relative |
| gsk-3958861 | E minor | 9A | 9B | relative |
| gsk-3967462 | E minor | 9A | 5A | other |
| gsk-3979989 | Eb minor | 2A | 3A | fifth |
| gsk-3980001 | D minor | 7A | 4A | other |
| gsk-398124 | D major | 10B | 10A | relative |
| gsk-3986537 | Gb minor | 11A | 11B | relative |
| gsk-3995054 | C major | 8B | 5A | parallel |
| gsk-4014747 | C minor | 5A | 6A | fifth |
| gsk-4014749 | C minor | 5A | 6A | fifth |
| gsk-4048367 | B minor | 10A | 10B | relative |
| gsk-4066359 | Eb major | 5B | 6B | fifth |
| gsk-4088665 | D minor | 7A | 8B | other |
| gsk-4093657 | Db minor | 12A | 2A | other |
| gsk-4093908 | C minor | 5A | 6A | fifth |
| gsk-4098993 | G minor | 6A | 6B | relative |
| gsk-4107957 | Db minor | 12A | 10A | other |
| gsk-4125044 | F minor | 4A | 3A | fourth |
| gsk-4173942 | C major | 8B | 9A | other |
| gsk-4188100 | Bb minor | 3A | 10A | other |
| gsk-4191993 | E minor | 9A | 10A | fifth |
| gsk-4207145 | Eb minor | 2A | 3A | fifth |
| gsk-423054 | D minor | 7A | 5A | other |
| gsk-4262569 | Eb minor | 2A | 2B | relative |
| gsk-4284574 | G major | 9B | 8A | other |
| gsk-4297635 | B minor | 10A | 9A | fourth |
| gsk-4325645 | C minor | 5A | 4A | fourth |
| gsk-4325646 | Gb minor | 11A | 10A | fourth |
| gsk-4360488 | F minor | 4A | 11A | other |
| gsk-4364668 | Ab minor | 1A | 2A | fifth |
| gsk-4399289 | C major | 8B | 6A | other |
| gsk-4424988 | Ab minor | 1A | 12A | fourth |
| gsk-4450726 | E major | 12B | 10A | other |
| gsk-4452003 | Gb minor | 11A | 7A | other |
| gsk-4498388 | D minor | 7A | 6A | fourth |
| gsk-4505122 | Eb major | 5B | 3A | other |
| gsk-4573655 | E minor | 9A | 8A | fourth |
| gsk-4666231 | F minor | 4A | 3A | fourth |
| gsk-4666417 | A major | 11B | 12B | fifth |
| gsk-4693198 | E major | 12B | 2A | other |
| gsk-4702235 | D major | 10B | 10A | relative |
| gsk-472626 | G minor | 6A | 7A | fifth |
| gsk-4779657 | Bb major | 6B | 6A | relative |
| gsk-4802314 | E minor | 9A | 10A | fifth |
| gsk-4817706 | Db minor | 12A | 1A | fifth |
| gsk-4823611 | A minor | 8A | 4A | other |
| gsk-4824580 | C minor | 5A | 6A | fifth |
| gsk-4868146 | F minor | 4A | 4B | relative |
| gsk-4873286 | Gb major | 2B | 11A | parallel |
| gsk-4898445 | Ab minor | 1A | 2A | fifth |
| gsk-4898455 | F minor | 4A | 3A | fourth |
| gsk-4920936 | Db minor | 12A | 11A | fourth |
| gsk-4927725 | Eb minor | 2A | 1A | fourth |
| gsk-4934196 | A minor | 8A | 6A | other |
| gsk-4941208 | F minor | 4A | 4B | relative |
| gsk-4950614 | E minor | 9A | 3A | other |
| gsk-4960012 | G minor | 6A | 1A | other |
| gsk-4981541 | Bb minor | 3A | 4A | fifth |
| gsk-4995597 | C major | 8B | 5A | parallel |
| gsk-4997222 | Db minor | 12A | 1A | fifth |
| gsk-5005412 | G minor | 6A | 7A | fifth |
| gsk-5013063 | E minor | 9A | 10A | fifth |
| gsk-5015793 | C major | 8B | 9B | fifth |
| gsk-5036476 | Gb minor | 11A | 10A | fourth |
| gsk-5078640 | F minor | 4A | 2A | other |
| gsk-5081990 | Gb minor | 11A | 10B | other |
| gsk-5085261 | A major | 11B | 10A | other |
| gsk-5103693 | F major | 7B | 4A | parallel |
| gsk-5263098 | G minor | 6A | 6B | relative |
| gsk-5264038 | E minor | 9A | 1A | other |
| gsk-5308082 | Db minor | 12A | 12B | relative |
| gsk-571009 | F minor | 4A | 5A | fifth |
| gsk-611797 | A major | 11B | 12A | other |
| gsk-631240 | G minor | 6A | 12A | other |
| gsk-634032 | E minor | 9A | 5A | other |
| gsk-677299 | Gb major | 2B | 11A | parallel |
| gsk-682724 | C major | 8B | 6A | other |
| gsk-74982 | C minor | 5A | 3A | other |
| gsk-774871 | B major | 1B | 8A | other |
| gsk-774874 | B minor | 10A | 12A | other |
| gsk-774875 | Gb minor | 11A | 5A | other |
| gsk-781373 | E major | 12B | 9A | parallel |
| gsk-796860 | Ab minor | 1A | 12A | fourth |
| gsk-814505 | A major | 11B | 8A | parallel |
| gsk-835903 | D major | 10B | 8A | other |
| gsk-839886 | D minor | 7A | 6A | fourth |
| gsk-846900 | E major | 12B | 9A | parallel |
| gsk-853834 | E major | 12B | 9A | parallel |
| gsk-873455 | E minor | 9A | 8A | fourth |
| gsk-883724 | F minor | 4A | 3A | fourth |
| gsk-903963 | F major | 7B | 4A | parallel |
| gsk-907837 | G minor | 6A | 3A | other |
| gsk-923397 | Bb minor | 3A | 5B | other |
| gsk-973819 | F minor | 4A | 5A | fifth |
| gsk-975137 | C minor | 5A | 3A | other |
| gsk-975138 | D minor | 7A | 2A | other |
| gsk-981591 | Bb minor | 3A | 10A | other |
| gsk-992081 | E major | 12B | 10A | other |
| gsk-997308 | C major | 8B | 6A | other |
