# Bundle size optimization

1. **Analyze the bundle.** Follow the `npx` rule in `SKILL.md` step 1.

   ```bash
   # Bundle analysis
   npx bundle-analyzer
   npx source-map-explorer build/static/js/*.js
   npx webpack-bundle-analyzer build/static/js/*.js
   # duplicate-package-checker-webpack-plugin (webpack plugin, not npx) — or use webpack-bundle-analyzer's duplicate view above
   du -sh node_modules/* | sort -hr | head -20  # largest deps
   ```

2. **Fix by issue.**

   | Issue | Solution |
   |-------|----------|
   | Large vendor bundle | Tree shaking, smaller alternatives |
   | Duplicate code | Extract to shared module |
   | Unused exports | Remove dead code with knip |
   | Moment.js | Use date-fns or dayjs (smaller) |
   | Lodash | Use lodash-es or import specific functions, not the whole library |
   | Large icons library | Import only needed icons |

3. **Set a budget.** Add a `size-limit` entry to `package.json` (or a `bundlewatch` config) capping
   `./build/static/js/*.js` at `200 kB` (gzipped) so CI fails on bundle growth; `bundlesize` has had
   no npm activity since 2024-03-15 — treat it as unmaintained.

**Reply:** go back to `SKILL.md` and run step 4 (Stop on a guardrail), step 5 (Check done) and Output.
