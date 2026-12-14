# Jotfolk en la web

Muestra las páginas publicadas desde la app («Publicar en la web…») en `/p/<slug>`. Lee la copia
de la página en Supabase Storage (bucket público `published`) y la sirve en una página que no
ejecuta nada: ni scripts, ni marcos, ni formularios. Los buscadores no las indexan: solo se llega
a ellas con su enlace.

- Desplegar: `npx wrangler deploy` desde esta carpeta (la primera vez, `npx wrangler login`).
- Probar: `node test/index.test.mjs`.
- El enlace que usa la app es `PublishingAPI.site`, en
  `Packages/JotfolkKit/Sources/JotfolkCore/Publishing.swift`.
