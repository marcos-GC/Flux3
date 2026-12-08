# Estudio del diseño de FLUX Studio (flux.bfl.ai/studio/create)

Análisis de la web de BFL (diciembre de 2026) para llevar su estilo a FLUX Studio para Mac:
tipografía, iconos y colores. Los valores salen de la propia página (variables CSS y estilos
calculados en el navegador), no de capturas a ojo.

![FLUX Studio de BFL](img/bfl-studio-create.png)

## Tipografía

| Uso | Familia | Tamaño / peso |
|---|---|---|
| Interfaz (todo) | **Geist** (Vercel, OFL) | 14 px base (`--type-base: .875rem`), 400 y 500 |
| Menú lateral | Geist | 16 px, 400 |
| Chips y botones | Geist | 12–14 px, 500 |
| Títulos | Instrument Sans / Geist | 20–26 px, 500, tracking −0,02 em |
| Etiquetas técnicas | IBM Plex Mono | 10,5–12 px, 500, tracking +0,08 em, mayúsculas |

Rasgos: casi nunca negrita (máx. 500), texto secundario en gris verdoso y no en gris puro,
títulos con el tracking ligeramente cerrado.

**En la app:** Geist (Regular, Medium, SemiBold y Bold) e IBM Plex Mono (Regular y Medium) van dentro de la app
(`Resources/Fonts`) y se registran al arrancar. `Font.ui(size:weight:)` sustituye a
`.system(size:weight:)` en todas las vistas y `Font.mono(size:)` a la monoespaciada.
Si las fuentes no están (p. ej. `swift run` fuera de la carpeta), se usa la del sistema.

## Iconos

[Lucide](https://lucide.dev) (licencia ISC): lineales, **trazo 1,75** sobre rejilla de 24,
extremos y uniones redondeados, 16 px junto a texto de 14 px. Ejemplos del menú: `compass`,
`image-plus`, `library`, `wand-sparkles`, `sparkles`, `search`.

**En la app:** la vista `Icon("nombre.sf.symbol", size:weight:)` dibuja el equivalente de
Lucide (tabla en `scripts/lucide/map.json`) como imagen-plantilla vectorial, así que toma el
color del texto y funciona también en menús y selectores. El tamaño es 1,2 × el de la letra
(como en la web) y el trazo, 1,75 escalado (algo más grueso con `weight` medio o negrita).
Lo que no tiene equivalente sigue saliendo como SF Symbol.

![Iconos Lucide de la app](img/iconos-lucide.png)

## Colores

| Token | Claro | Oscuro | En la app |
|---|---|---|---|
| Fondo | `#F8F7F2` | `#141414` | `Theme.background` |
| Barra lateral | `#F2F0E9` | `#0F0F0F` | `Theme.sidebar` (barra izquierda, tira de resultados, Asistente) |
| Tarjeta | `#FDFDFC` | `#1C1C1C` | `Theme.surface`, `Theme.control`, `Theme.field` |
| Secundario / hover | `#F0EEE5` | `#262626` | `Theme.hover`, `Theme.placeholder` |
| Elegido en la barra | `#E2E0D4` | `#262626` | `Theme.selection` |
| Borde | `#E6E3D6` | `#2B2B2B` | `Theme.border` |
| Texto | `#07130E` | `#FAFAFA` | `Theme.textPrimary`, `Theme.action` |
| Texto secundario | `#5C6660` | `#A3A3A3` | `Theme.textSecondary` |
| Sobre botón principal | `#F9F9F5` | `#0A0A0A` | `Theme.onAction` |
| Marca (violeta) | `#7769BF` | `#BAA3FF` | `Theme.brand` |
| Error | `#DC2828` | `#D54444` | `Theme.danger` |
| Éxito | `#22774E` | `#A5CFB0` | `Theme.success` |

El fondo no es blanco ni gris: es un crema cálido con un punto de amarillo, y el texto es un
casi negro con un toque verde. Bordes también cálidos. En oscuro, en cambio, grises neutros.

## Formas

- Radio base 10 px (`--radius: .625rem`); botones y elementos del menú, 6 px; tarjetas, 8 px.
- Chips en píldora con borde de 1 px y fondo de tarjeta.
- Caja del prompt: tarjeta con radio 28 px (la app ya lo usaba: `Theme.cornerPromptBar`).
- Elemento elegido del menú: fondo crema más oscuro y texto normal, **no** invertido en negro.
- Sombras casi imperceptibles.

## Qué queda fuera (de momento)

- Instrument Sans para títulos: se usa Geist para no cargar más fuentes.

## Añadido después (maqueta validada)

- Barra lateral ancha (208 px) con el nombre a la derecha del icono, motor en dos píldoras
  y títulos de sección en monoespaciada.
- IBM Plex Mono para cifras, costes, atajos y etiquetas pequeñas.
- Chips de las cajas de prompt y de las barras de herramienta: solo el icono, con su nombre
  (y el valor elegido) en una nube al pasar el ratón.
