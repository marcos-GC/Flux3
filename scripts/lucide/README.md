# Iconos (Lucide)

La app dibuja sus iconos con [Lucide](https://lucide.dev) (licencia ISC), la misma
colección que usa FLUX Studio de BFL. Cada SF Symbol que usa el código se traduce a su
equivalente de Lucide según `map.json` (sufijo `:fill` = relleno).

Para añadir o cambiar un icono:

```bash
cd scripts/lucide && npm install && npm run gen
```

Eso vuelve a escribir `Sources/FluxCore/LucideData.swift`. Un SF Symbol que no esté en
`map.json` se sigue viendo como SF Symbol.
