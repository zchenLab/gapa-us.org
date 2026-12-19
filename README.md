# gapa-us.org

Website for GAPA, served by GitHub Pages at https://gapa-us.org.

- Static site (no build step). Look adapted from a website starter template: `css/site.css` is its stylesheet, `css/gapa.css` adds the GAPA sections.
- Fonts in `assets/fonts/` (EB Garamond, Cormorant Garamond, Source Sans 3) are under the SIL Open Font License; license files are beside them.
- The globe (`js/globe.js`, map data `assets/world.json` from Natural Earth) shades countries from the `data-counts` numbers on the canvas in `index.html`. Those numbers are samples: replace them or delete the `<figure class="home-network">` block.
- Join and mailing-list forms send to the Supabase membership database through `js/membership.js` (see `database/README.md`).
- Edit `index.html` to change content. Text in `[brackets]` is placeholder.
- `CNAME` holds the custom domain. Do not delete it.
