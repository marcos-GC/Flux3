# Caja del prompt: análisis de FLUX Studio (BFL) y rediseño

Basado en una grabación de pantalla de flux.bfl.ai/studio/create (diciembre de 2026).

![Menús de la caja del prompt en FLUX Studio de BFL](img/bfl-caja-prompt.png)

## Cómo es en BFL

**Estructura en dos filas**, dentro de una tarjeta casi blanca con radio grande:

1. Icono de subir imagen (referencias) · texto «Describe an image» · botón redondo de enviar
   (crema; la flecha, gris).
2. Una fila de chips pequeños en píldora: modelo (con su nombre y ⌄), modo (solo un diamante),
   proporción («Auto»), resolución («1MP»), búsqueda web (solo un globo), número de imágenes
   (rejilla 2 × 2 con las casillas llenas) y, a la derecha, el coste en monoespaciada
   («1.5 credits»).

**Cada chip abre un menú flotante encima**, sin flecha, con el mismo crema de la tarjeta, borde
fino y sombra casi invisible. La opción elegida va sobre un crema más oscuro y en peso medio;
la que está bajo el ratón, sobre un gris cálido muy claro. El chip abierto también se oscurece.

**Tres formas de explicar sin ocupar sitio:**

- **Nube negra al lado** al pasar el ratón por una opción (modelos): nombre en blanco y una
  frase en gris claro. Sale por el lado libre del menú.
- **Subtítulo bajo cada opción** cuando hay pocas y la diferencia importa (Fast / Quality).
- **Cabecera con título y una frase** cuando el chip es solo un icono (Web search).

**Detalles visuales:** las proporciones en dos columnas (horizontal a la izquierda, su vertical
al lado) con un rectángulo que dibuja la forma; la cantidad, con la rejilla de casillas; menús
cortos de una columna (1MP, 2MP…).

## Lo que teníamos

- Una sola fila con 9 chips **con texto** («Modelo», «Referencias», «Proporción», «Resolución»,
  «1 imagen», «Ajustes», biblioteca, «Mejorar») y el botón de generar al final de esa fila.
- Los chips abrían un *popover* de macOS (con flecha, fondo del sistema) con una lista simple.
- El modo (rápido / calidad) y la consulta en internet estaban escondidos dentro de «Ajustes»,
  con controles segmentados y textos largos debajo.
- Las explicaciones de los modelos no estaban en ningún sitio de la caja.

## El rediseño (mismas funciones)

| Antes | Ahora |
|---|---|
| Chip «Referencias» | Icono de subir imagen a la izquierda del texto, con el número de referencias en un punto |
| Generar al final de los chips | Botón redondo en la fila del texto: crema si no se puede, casi negro si sí |
| Chip «Modelo» | Nombre del modelo + ⌄; al pasar por cada modelo, nube negra con su descripción |
| Modo, dentro de Ajustes | Chip solo con icono (rayo / diamante); menú con subtítulo bajo cada opción |
| Proporción en lista larga | Rejilla de dos columnas con la forma dibujada de cada proporción |
| Resolución «1K · 1 MP» | Chip corto («1K»); la lista conserva el texto completo |
| Internet, dentro de Ajustes | Chip con un globo; menú con cabecera explicativa y nube por opción |
| «1 imagen» | Rejilla 2 × 2 con las casillas llenas y el número |
| «Ajustes» | Icono de deslizadores: seguridad, semilla/pasos (Klein) y tamaño exacto |
| Biblioteca y «Mejorar» | Mismos menús, como chips redondos de solo icono (la varita, en el violeta de la marca) |
| Coste en gris | Coste en IBM Plex Mono, a la derecha |

Todos los selectores con chip de la app (vídeo, editar, ampliar, collage, historial) usan ya el
nuevo menú flotante, así que el estilo es el mismo en todas las barras. Se cierra al elegir, al
hacer clic fuera o con Esc.

## Piezas de código

- `Views/Components/FloatingMenu.swift`: `floatingMenu(isPresented:edge:)`, la nube
  (`DetailCloud`), los dibujos de los chips (`MenuGlyph`: icono, cantidad, proporción) y la
  lista de opciones (`MenuOptionList`: una o dos columnas, subtítulos, nube al pasar el ratón).
- `Views/Components/Chip.swift`: `Chip` (píldora fina, solo icono o con ⌄) y `ChipPicker`, con
  parámetros nuevos opcionales (`detail`, `subtitle`, `glyph`, `columns`, `note`, `iconOnly`…).
- `Views/PromptBarView.swift`: la caja en dos filas.
