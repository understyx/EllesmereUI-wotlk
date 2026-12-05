# Agent Instructions

- If we come across a possible performance bottleneck, log it for future analysis.
- If we come across dead code (Retail only code path). log it for future deletion / rewrite.
- When asked to push to GitHub or do a new release, first make sure all translation strings are translated: run `.tools/extract-locale-keys.sh` to refresh `Locales/_keys.txt`, run `.tools/check-hardcoded-translations.sh`, and confirm every key in `_keys.txt` has a translation in each `Locales/*.lua` file (deDE, esES, esMX, frFR, itIT, koKR, ptBR, ruRU, zhCN, zhTW). Add any missing translations before pushing.
