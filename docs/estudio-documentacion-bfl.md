# Estudio de la documentación de Black Forest Labs: cómo usar FLUX 3 en FLUX Studio

**Fuente:** https://docs.bfl.ai (se sirve también como docs.bfl.ml). Leída el **5 de diciembre de 2026**.
**Qué se leyó:** las 119 páginas del índice oficial (`llms.txt`) y su volcado completo (`llms-full.txt`), la especificación OpenAPI (`https://api.bfl.ai/openapi.json`), la página de precios de la documentación y la de bfl.ai (de ahí salen las cifras, porque en la documentación se cargan dinámicamente) y las notas de versión hasta el 3-12-2026.
**Fuera de alcance:** FLUX 3 Action (robótica, 6 páginas) y el entrenamiento de LoRAs. Solo se resumen en una línea.

Convenciones: los nombres de campos, valores y prompts van en inglés, tal como los acepta la API. ⚠️ marca una contradicción entre páginas o algo que la documentación no aclara.

---

## 0. Lo más importante, en una página

1. **Hay dos modelos de imagen.** `POST /v1/flux-3-image` (FLUX 3 Image, octubre de 2026) y `POST /v1/flux-3.1-image` (**FLUX 3.1 Image, disponible desde el 3-12-2026**). Sus contratos son distintos: las cajas, la máscara, el tamaño, los modos y el grounding se piden de otra forma (§3). **FLUX Studio solo usa hoy `flux-3-image`.**
2. **El prompt lo es todo.** No existen `negative_prompt`, `seed`, `guidance`, `steps` ni `prompt_upsampling` en FLUX 3/3.1 Image. Un campo desconocido devuelve **HTTP 422**.
3. **Un prompt corto funciona.** El modelo lo expande antes de generar (estado `Reasoning`) y devuelve el texto expandido en `result.prompt`. Escribe más solo para controlar algo concreto: posiciones, luz, texto o qué se conserva.
4. **Editar es enviar `images` y escribir el cambio como instrucción.** No hay modo de edición. Las imágenes se citan por posición: "image 1" es la primera.
5. **Las cajas fijan dónde va cada cosa.** En FLUX 3 van **dentro del prompt** como JSON en una cuadrícula de 0–1000; en FLUX 3.1 van en el **campo `bounding_boxes`** con coordenadas de 0–1. En los dos el orden es `[top, left, bottom, right]`.
6. **Descarga el resultado en cuanto esté listo.** La URL de `result.sample` caduca (⚠️ 1 h según las páginas de FLUX 3, 10 min según la guía de integración, ~2 h en vídeo). Usa siempre el `polling_url` devuelto y no envíes `x-key` a la URL de descarga.
7. **Precio de FLUX 3 Image por imagen:** 768sq $0.041 · 1k $0.048 · 1.5k $0.07 · 2k $0.10 · 4k $0.607. **FLUX 3.1 Image** sale mucho más barato a 4K: quality $0.28 y fast $0.11 de tarifa, con un 50 % de descuento hasta el 17-12-2026 y un 25 % hasta el 31-12-2026.

---

## 1. Mapa de la documentación

| Sección | Páginas | Relevancia para la app |
|---|---|---|
| Get Started | Introducción, Quick Start, Pricing, Organizaciones/Proyectos, Equipo, Créditos | Media (cuenta, precios) |
| FLUX 3.1 Image | Overview, Edit and control, Bounding boxes | **Alta (nuevo)** |
| FLUX 3 Image | Overview, Text to Image, Image Editing, Bounding boxes, Klein | **Alta (lo que usa la app)** |
| FLUX 3 Video | Overview, Video | Alta |
| FLUX 3 Action | 6 páginas (robótica, juegos, drones) | Ninguna |
| FLUX.2 | Overview, Editing, Text to Image, entrenamiento de Klein | Baja (generación anterior) |
| FLUX Tools | Video Edit, Video Upscale, Outpainting, Erase, Deblur, VTO | Alta |
| API | Integration Guide, MCP server, Errors | Alta |
| Prompting (imagen) | Summary, Basics, Building, Style & Text, Technical, Layout, Reference, Editing (overview, single, multi) | **Alta** |
| Prompting (vídeo) | Overview, T2V, Audio, I2V, Editing, Camera cheatsheet | Alta |
| Casos de uso | 24 guías (fotorrealismo, hex, JSON, tipografía, interiorismo, render de bocetos…) | Alta como recetario; ejemplos hechos con FLUX.2 |
| Cookbook | Video quickstart, Start from images, Recast/continue, Multi-shot | Media (⚠️ usa un contrato de API distinto, §6.9) |
| Legado | Kontext, FLUX1.1 [pro]/Ultra, FLUX.1 Fill/Expand, finetunes | Baja |
| API reference | Un endpoint por página y la OpenAPI | **Alta** |

Enlace roto: la página "Migrate from FLUX.2" (`/flux_3/flux3_image_migrate`), que se cita en la guía de prompting, no existe y redirige a Bounding boxes.

---

## 2. API: conceptos comunes

### 2.1 Autenticación y hosts
- Cabecera `x-key: <API key>` y `Content-Type: application/json`. Todo va en JSON: las imágenes y los vídeos se envían como **URL http(s) o base64** (en los ejemplos, data URL del tipo `data:image/png;base64,...`). No hay multipart.
- Hosts: `api.bfl.ai` (global, con failover entre clústeres), `api.eu.bfl.ai` (solo UE, apto para RGPD) y `api.us.bfl.ai`.
- Las API keys pertenecen a un **proyecto**, tienen la forma `bfl_…` y solo se muestran una vez. Los créditos son de la **organización**: 1 crédito = $0.01.

### 2.2 Flujo asíncrono
1. `POST /v1/<endpoint>` devuelve `{id, polling_url, cost, input_mp, output_mp}`. `cost` va en créditos.
2. `GET polling_url` (con `x-key`) cada 1–1,5 s en imagen y cada 2–5 s en vídeo. **No construyas la URL a mano**: apunta a la región que tiene la tarea. También existe `GET /v1/get_result?id=`.
3. Valores de `status`: `Pending`, `Reasoning` (el modelo planifica; es normal que tarde), `Generating`, `Ready`, `Request Moderated`, `Content Moderated`, `Error`, `Task not found` y `No Card Generated` (está en el enum pero ninguna página lo explica; trátalo como error).
4. Con `Ready` llegan `result.sample` (la URL), `result.prompt` (el **prompt expandido**, muy útil para ver cómo interpretó el modelo un prompt corto) y `result.duration`. La última respuesta del polling puede incluir `cost`, el coste liquidado.
5. Webhooks: `webhook_url` y `webhook_secret` existen en FLUX 3.1 Image, en las herramientas de imagen y en Video Upscale. **No existen** en FLUX 3 Image, Klein, FLUX 3 Video, Video Edit ni Outpainting: enviarlos da 422.

### 2.3 Errores y qué hacer

| Código / estado | Causa | Acción |
|---|---|---|
| 400 | Referencia de más de 16 MP (FLUX 3) | Reducir la imagen |
| 402 | Sin créditos | Avisar y no reintentar |
| 403 | La key no tiene acceso | Revisar key o proyecto |
| 422 | Campo desconocido, prompt vacío, valor no válido, imagen de menos de 256×256 | `detail` dice qué campo falla |
| 429 | Demasiadas tareas | Backoff exponencial. Límite: **24 concurrentes** en la mayoría de endpoints (6 en kontext-max) y **5 vídeos concurrentes por organización** |
| 500/503 | Fallo del servidor | ⚠️ Una tarea fallida puede llegar como **503 con JSON normal**: lee `status` antes de tratarlo como caída. En vídeo, 503 con `Retry-After` significa reintentar el mismo polling, no reenviar el trabajo |
| `Request Moderated` | El prompt o una imagen se bloqueó | Cambiar la entrada; reenviarla igual vuelve a fallar |
| `Content Moderated` | Se bloqueó la salida | Ajustar el prompt |
| `Error` | Fallo de la tarea | Reenviar una vez si era transitorio |

En la moderación, `details["Moderation Reasons"]` es un array de categorías (`Violence`, `Sexual Content`, `Self Harm`…) que la app puede mostrar.

**`safety_tolerance`** (0 es lo más estricto; por defecto 2):
- 0–4 en FLUX 3 Image, 3.1, Klein, FLUX 3 Video, Video Edit y Video Upscale.
- 0–5 en FLUX.2, Erase, Deblur, Outpainting y VTO.
- 0–6 en FLUX.1.

La OpenAPI acepta hasta 6 en todos, pero por encima del máximo de cada endpoint hace falta una política de moderación aprobada para la organización; sin ella, 422.

### 2.4 Resultados: descarga y almacenamiento
- Las URLs `delivery.*.bfl.ai` no tienen CORS, caducan y no están pensadas para servirse directamente. **Descárgalas en cuanto lleguen.** Si hay cortafuegos, permite `*.bfl.ai`.
- ⚠️ Caducidad: las páginas de FLUX 3 y 3.1 dicen **1 hora**; la guía de integración, **10 minutos**; vídeo, **~2 h** (y 1 h en otra página). Lo seguro es descargar al instante.

---

## 3. Modelos de imagen: FLUX 3, FLUX 3.1 y Klein

### 3.1 FLUX 3 Image: `POST /v1/flux-3-image`

| Campo | Valores | Por defecto | Notas |
|---|---|---|---|
| `prompt` | string | obligatorio | Incluye las cajas (JSON al final) |
| `images` | string o array, de 1 a 10 | — | URL o base64. Cada una ≥256×256 y ≤16 MP |
| `aspect_ratio` | `auto`, `21:9`, `2:1`, `16:9`, `3:2`, `7:5`, `4:3`, `5:4`, `1:1`, `4:5`, `3:4`, `5:7`, `2:3`, `9:16`, `1:2`, `9:21` | `auto` | Con `auto` gana la proporción que pida el prompt; si no pide ninguna, se usa la de la **primera** imagen; sin imágenes decide el prompt o sale 1:1 |
| `resolution` | `768sq`, `1k`, `1.5k`, `2k`, `4k`, `match_input` | `1k` | `match_input` (solo en ediciones): mismo tamaño que la imagen 1, hasta 4 MP. Si se fija `aspect_ratio`, sale en el tier más cercano |
| `width` + `height` | 256–6256 px por lado | — | Hasta 16,8 MP (**4 MP con referencias**) y relación máxima de 8:1. Mandan sobre `resolution` y `aspect_ratio` |
| `grounding` | bool | `true` | Busca en la web e imágenes antes de generar (objetos, lugares y carteles reales). `false` es más rápido |
| `safety_tolerance` | 0–4 | 2 | |
| `version` | `latest` | `latest` | Más adelante habrá versiones fechadas fijables |
| `user` | string de hasta 256 | — | Id opaco del usuario final |

No tiene `seed`, `output_format`, webhook ni `mode`. La salida es PNG según el MCP. Sobre tamaños:
- `4k` puede tardar varios minutos.
- `width`/`height` y `match_input` se cobran al tier más pequeño que tenga al menos esos píxeles; por encima de ~4 MP se cobra el precio de `4k`.
- Cambiar la resolución genera **otra imagen**: la composición puede variar respecto al borrador.

### 3.2 FLUX 3.1 Image: `POST /v1/flux-3.1-image` (nuevo, 3-12-2026)

| Campo | Valores | Por defecto | Notas |
|---|---|---|---|
| `prompt` | string | obligatorio | Las cajas **no** van aquí: se citan como `<id>` |
| `images` | hasta 10 (**9 si hay `mask`**) | — | URL o base64, **20 MB** cada una |
| `mask` | string | — | **Máscara pintada** sobre la imagen 1: blanco = puede cambiar, negro = se conserva **idéntico al píxel**, gris = mezcla lineal. Debe tener la proporción de la imagen 1. Cuenta como imagen 10 |
| `bounding_boxes` | 1–32 cajas | — | `{id, desc, bbox}` o `{id, desc, from, src_bbox, tgt_bbox}`, en coordenadas **0–1** |
| `aspect_ratio` | los 15 ratios, `auto`, `match_first_image` | `auto` | `auto` elige a partir del prompt |
| `resolution` | `1MP`, `2MP`, `4MP`, `8MP`, `12MP`, `16MP`, `1k`, `2k`, `4k`, `hd`, `fhd`, `qhd`, `uhd`, `match_first_image`, `auto` | `auto` | `hd`/`fhd`/`qhd`/`uhd` fijan 16:9 (añade `aspect_ratio: "9:16"` para vertical). No admite `768sq` ni `1.5k` |
| `width` + `height` | 0,25–16,82 MP, lado mínimo 177 px, relación máxima de 8:1 | — | **Sin múltiplos de 16** |
| `mode` | `quality`, `fast` | `quality` | `quality`: tipografía, detalle fino, coherencia multirreferencia y 4K. `fast`: volumen, previsualizaciones, menos latencia |
| `grounding` | `off`, `auto`, `force` | **`off`** | ⚠️ Lo contrario que en FLUX 3, donde viene activado. `force` busca siempre (y si falla sigue sin ello) |
| `output_format` | `jpeg`, `png` | `jpeg` | |
| `safety_tolerance` | 0–4 | 2 | |
| `webhook_url`, `webhook_secret` | | | Con webhook, la respuesta trae `status: "processing"` y no trae `polling_url` |

**Para conservar el tamaño en una edición:** `resolution: "match_first_image"` y `aspect_ratio: "match_first_image"` (dentro del rango de 0,25 a 16,82 MP). Según la documentación, las ediciones locales sin máscara a `match_first_image` **conservan solas las zonas que no se tocan**.

**Qué control usar en una edición (tabla oficial de 3.1):**

| Control | Para qué | Conservación de píxeles |
|---|---|---|
| Instrucción sin máscara | Reemplazar, añadir o reestilizar, sobre todo cuando el objeto nuevo, sus sombras o reflejos salen de la silueta original | A `match_first_image` conserva lo no tocado sin recortar sombras ni voladizos |
| `bounding_boxes` | Colocar, mover, redimensionar o quitar dejando que luz y sombras se adapten | Guía la colocación pero no bloquea píxeles |
| `mask` | Bloqueo estricto fuera de un contorno fijo | Negro = idéntico a `images[0]` |

Consejos para la máscara: deja margen blanco para sombras, reflejos y reemplazos más grandes, y usa el gris solo como un borde estrecho de suavizado (una franja gris ancha produce "fantasmas"). Si el objeto nuevo o su sombra necesitan crecer fuera de la huella antigua, usa una instrucción sin máscara o cajas.

### 3.3 FLUX 3 Image Klein: `POST /v1/flux-3-image-klein`
- Versión de 5,6B parámetros con pesos abiertos (FLUX Kommunity License), orientada a edición. **Acepta la misma petición que FLUX 3 Image**: basta cambiar el endpoint.
- Añade `seed` (0–4294967295), `steps` (1–16, por defecto 16) y `output_format` (`jpeg`/`png`). **No tiene `match_input` ni `grounding`**, y `width`/`height` empiezan en 64 px.
- Precio: 768sq $0.008 · 1k $0.009 · 1.5k $0.011 · 2k $0.014 · 4k $0.036, unas 5 veces más barato que FLUX 3. Sirve para borradores baratos y ediciones de alto volumen.
- La API pasa siempre el prompt por un *prompt upsampler* propio (de 9B).

### 3.4 ¿Cuál usar?

| Necesidad | Recomendación según la documentación |
|---|---|
| Máxima calidad, tipografía y 4K | FLUX 3.1 `quality` (y a 4K es más barato que FLUX 3) |
| Volumen o previsualizaciones rápidas | FLUX 3.1 `fast`, o Klein (lo más barato), o FLUX 3 a `768sq` |
| Edición con bloqueo de píxeles exacto | FLUX 3.1 con `mask` (FLUX 3 no tiene máscara) |
| Cajas estructuradas en un campo propio | FLUX 3.1 |
| Lugares, marcas o carteles reales | `grounding` (true en FLUX 3, `force`/`auto` en 3.1) |
| Reproducibilidad con seed | Solo Klein (FLUX 3 y 3.1 no tienen seed) |
| FLUX.2 / Kontext / FLUX1.1 | Generaciones anteriores; Kontext remite a FLUX.2. Ninguna página compara FLUX 3 con FLUX.2 |

---

## 4. Guía de prompting de imagen (FLUX 3 / 3.1)

### 4.1 Principios
- **Describe la imagen terminada.** Sujeto, entorno, luz y encuadre. En FLUX 3 se escribe en frases, no en listas de palabras clave: las frases explican relaciones (quién sostiene qué, qué está detrás de qué, de dónde viene la luz).
- **Solo lo visible.** Fuera "beautiful", "masterpiece", "8k", "highly detailed" o "ultrarealistic". Para dar realismo, describe lo que registraría una cámara: "visible grain", "slight chromatic aberration at the edges", "sharp texture detail on the bark". Si se usa una palabra de realismo genérica, basta una.
- **Estructura orientativa** (pon primero lo que más importe):
  1. Tipo de imagen y medio en la frase de apertura (`High-angle black and white photograph with a grainy film texture`).
  2. Sujeto y lo que hace.
  3. Entorno.
  4. Luz: fuente, dirección, calidad, color y qué hace.
  5. Encuadre y detalles: plano, ángulo, lente, profundidad de campo.
- Plantilla flexible: `[Subject], [location], [style], [camera settings], [lighting], [colors], [effect], [additional elements]`. No es una lista que haya que rellenar entera.
- **Itera cambiando un detalle cada vez.** Prueba la redacción a `768sq` (FLUX 3) o en `fast` (3.1). Como no hay seed, mira más de un resultado antes de decidir que un cambio no sirvió. También se puede editar encadenando: cada resultado se reenvía con un solo cambio.
- **Prompts largos solo cuando aportan:** varios sujetos, una composición precisa o texto. Quita cualquier frase que no describa algo visible.
- Si la imagen se abre más de lo deseado, pon primero el sujeto y el encuadre y deja el entorno para después: `Person with a strong determined expression, forest fire in the background, close-up shot` controla mejor que `Person standing inside a forest fire, …, close-up shot`.

### 4.2 Estilo, cámara y luz
- Nombra la cámara, la lente o la película en vez de "professional photo", y di qué efecto produce: `Shot on Hasselblad X2D, 80mm lens, f/2.8, natural lighting`; `Shot on Kodak Portra 400, natural grain, organic colors`; `Canon 5D Mark IV, 24-70mm at 35mm, golden hour, shallow depth of field`.
- Estilos de foto: moderno ("shot on Sony A7IV, clean sharp, high dynamic range"), digicam de los 2000 ("early digital camera, slight noise, flash photography, candid"), 80s ("film grain, warm color cast, soft focus") y analógico (Portra 400).
- Concreto mejor que vago: "the grainy texture of mid-20th-century color film" dice más que "vintage".
- **Luz:** fuente, calidad (soft/harsh/diffused), dirección, temperatura e interacción con las superficies. Ejemplos oficiales: "soft window light from the left"; "Dappled natural sunlight filters through the trees, creating bright highlights against earthy brown and deep green shadows"; "lit by harsh, direct camera flash that casts sharp shadows".
- Chuleta de cámara:

  | Término | Efecto |
  |---|---|
  | f/1.4–2.8 | Fondo desenfocado |
  | f/8–16 | Todo nítido |
  | 24mm | Gran angular |
  | 35mm | Documental |
  | 50mm | Neutro |
  | 85mm | Retrato |
  | 135mm o más | Compresión |
  | Macro | Primerísimo plano |
  | Anamorphic | Bokeh ovalado |

- Chuleta de luz: golden hour (cálida y suave), blue hour (fría), overcast (plana, ideal para producto), Rembrandt, split, chiaroscuro, rim light, practical lighting (fuentes visibles en el cuadro).
- Composición: rule of thirds, leading lines, capas de primer plano y fondo, low/high angle, dutch angle, simetría, negative space.
- Efectos: usa uno o dos (film grain, bloom, motion blur, bokeh); muchos dispersan la imagen.
- **Estilo desde una referencia:** `Turn Image 1 in the Style of Image 2`.
- Fórmula que la documentación da para FLUX.2 [klein], probablemente útil en general: `[Scene]. Style: … Mood: …`.

### 4.3 Proporción y resolución

| Ratio | Uso |
|---|---|
| 21:9, 2:1 | Panorámicas, banners |
| 16:9 | Escenas horizontales, cabeceras |
| 3:2, 7:5, 4:3 | Foto, documental, **interiores**, grupos |
| 5:4, 1:1, 4:5 | Producto, retrato, redes sociales |
| 3:4, 5:7, 2:3 | Carteles, portadas, moda |
| 9:16, 1:2, 9:21 | Móvil, torres, cascadas |

- **El ratio y el prompt deben coincidir.** En 21:9, da al modelo algo con lo que llenar el ancho ("cliffs on one side, turquoise sea on the other").
- En texto a imagen no cuadrado, **fija siempre el ratio**: sin referencias, `auto` sale 1:1.
- En ediciones, `auto` conserva el encuadre. Para cambiar el formato (por ejemplo, de cuadrado a banner 16:9), fija el ratio y describe qué ocupa el espacio nuevo.

### 4.4 Sin prompt negativo: describe lo que sí quieres

| En vez de | Escribe |
|---|---|
| no people | empty, deserted, solitary |
| no text | clean surfaces, unmarked, blank |
| no clutter | plain studio backdrop in one color |
| a room with no furniture | a spacious empty room with polished wooden floors |
| no modern elements | traditional, period-accurate |
| not dark | brightly lit, sun-drenched |

Si un elemento no deseado sigue apareciendo, describe con más detalle lo que debe ocupar ese espacio, menciónalo al principio y dale contexto. En una edición, "Remove the cat from the sofa" **es una instrucción válida**, no una negación.

### 4.5 Texto en la imagen
1. **Comillas con las palabras exactas**, con las mayúsculas y la puntuación que quieras. `\n` dentro de la cita marca un salto de línea.
2. **Dónde va:** "Below the scene, bold serif typography reads "…"", "runs down the left side of the frame".
3. **Cómo es:** peso, caja, color, carácter. Un nombre de fuente sirve como comparación ("reminiscent of Helvetica or Inter"). También vale para otras escrituras: `The text reads "東京"` con el prompt en inglés.
- En carteles, packaging y señalética, **una caja por bloque de texto**, con las palabras citadas en el `desc`.
- Divide el texto largo en bloques, una caja por línea.
- **Revisa todas las cadenas** del resultado antes de publicar, sobre todo la letra pequeña.

### 4.6 Colores exactos
Un código hex **asociado a un objeto concreto**: `change the color of only one bird in the middle to #e01075`. "Use #FF0000 somewhere" da resultados inconsistentes. Los degradados se piden con color inicial y final. Comprueba el color si importa.

### 4.7 Layouts con cajas (generación)
- El prompt es **una descripción + un JSON**. La descripción nombra cada elemento con `<id>` (en minúsculas y con número: `sofa_1`) junto a la palabra a la que se refiere. Después van las filas `{"id", "bbox", "desc"}`: `bbox` dice dónde está y `desc` cómo es (material, color, pose, detalles).
- Describe también las posiciones con palabras ("in the left foreground", "in her lap").
- Fija el `aspect_ratio` **antes** de colocar las cajas: la cuadrícula se estira con el encuadre. En 2:3, un cuadrado necesita una caja de 150 unidades de ancho por cada 100 de alto.
- Si los objetos se solapan, solapa las cajas (el perro dentro de la caja de su dueño). Para una multitud lejana, una sola caja.
- **Las cajas guían; no recortan.** Un elemento puede salirse un poco.
- Las cajas muy pequeñas fallan: un elemento nuevo en unos 40×25 px a menudo no aparece.
- La documentación recomienda que un LLM redacte la descripción y las cajas a partir de la idea breve y el ratio.
- Si algo sale en el sitio equivocado, revisa que el `<id>` coincida, que el orden sea **y antes que x** y que el tamaño encaje.
- Conversión de píxeles: `[round(top/h*1000), round(left/w*1000), round(bottom/h*1000), round(right/w*1000)]` en FLUX 3, o lo mismo dividido entre 1 (de 0 a 1) en 3.1.

---

## 5. Edición de imágenes

### 5.1 Instrucción en una sola imagen
Escríbela en tres partes:
1. **Nombra el objetivo** de forma que solo una cosa encaje (posición, tamaño, color, qué tiene al lado).
2. **Qué cambia y en qué:** "Replace the flower with a slice of lemon", "Change the jacket from red to blue".
3. **Qué se conserva** cuando importa: "keep her pose", "keeping all lace embroidery details white".

Para cambios múltiples, escribe un *registro de edición*: `Modify <ref_image_0> by making three replacements. On the lower left path, replace … with …. On the lower right, replace … . Keep the rest of the scene exactly unchanged, preserving [enumera cada elemento importante].` Enumerar lo que se conserva funciona mejor que decir solo "the rest of the image".

| En vez de | Escribe |
|---|---|
| Make it better | Warm the light to late-afternoon sun and soften the shadows on her face. Keep the background unchanged. |
| Change the shirt | Change the man's grey T-shirt to #c0392b, keeping the print on the front. |
| Remove the car (si hay dos) | Remove the white car parked on the right. Keep the red car and the street unchanged. |
| Add some text | Add the words 'Open late' in white sans-serif letters on the shop window. |

Ejemplos oficiales de FLUX 3:
- `Change only the wording on the neon sign to the exact text "zum Schlappen". Keep the original sign's placement, mounting, glow color, perspective and the surrounding nighttime street scene.`
- `Recolor only the white and black FUR of the cow. White fur becomes light muted green-teal #8bc4bb … Keep the exact patch shapes, fur texture, original shadows … Preserve the entire pasture, tree line, sky, camera framing and lighting.`
- `Open the owl's eyes naturally. Preserve its identity, head position, feather pattern, pose, lighting and the rest of the scene.`
- Cambios de luz, clima o estación: basta con "Change it to Night" o "Change this to Winter". Desde octubre, FLUX 3 sigue mejor los cambios globales (clima, reiluminación, gradación de color, restauración, texto, movimientos de cámara).

Los píxeles fuera de lo editado **suelen** quedar igual, pero las sombras, los reflejos y la luz cercana pueden cambiar. Nómbralos si importan. FLUX 3 expande la instrucción y a menudo **añade él mismo una caja** al elemento nombrado; se ve en `result.prompt`.

### 5.2 Multirreferencia (hasta 10)
- "Image 1" es la primera de `images`. Usa siempre las mismas palabras para referirte a cada imagen.
- **Di qué aporta cada una:** sujeto ("the woman in image 2"), producto ("the bottle from image 3, label facing the camera"), entorno ("the kitchen in image 1") o estilo ("in the style of image 4").
- **Di cómo se relacionan:** "the person from image 1 wears the jacket from image 2 and stands in the kitchen from image 3".
- **La imagen base va primero:** marca la proporción con `auto` y el tamaño con `match_input`.
- Ejemplo oficial para interiorismo: `Furnish the exact room in image 1 with the following items: the bed from image 2 on the left side of the room near the wall. on top of the bed the cushion from image 3. on the floor the carpet from image 4`.
- Otros: `replace the cartridge from image 1 with the van in image 2, adjust the lighting on the van to integrate well within image 1`; `use image 2 texture and shape to create a bag, and replace the bag in image 1. use #CC5500, #F5A623 #6B8E23 colors for the new bag.`
- Para fijar dónde va un objeto de otra imagen, añade filas con `from: "ref_image_1"`. Ejemplo oficial: una lámpara de la imagen 2 sobre el aparador de la imagen 1, con el aparador y el cuadro como filas *Keep*. En multirreferencia, la colocación es una sugerencia fuerte, no una regla.

### 5.3 Edición con cajas
**FLUX 3** (en el prompt, cuadrícula de 0–1000). La imagen se cita como `<ref_image_0>` (la segunda es `ref_image_1`).

| Fila | `from` | `src_bbox` | `tgt_bbox` | Efecto |
|---|---|---|---|---|
| Keep | `"ref_image_0"` | su caja | la misma | Se queda donde está |
| Move | `"ref_image_0"` | su caja | caja nueva | Mover o redimensionar |
| New | `null` | `null` | caja | Genera `desc`: añade, reemplaza o recolorea |
| Remove | `"ref_image_0"` | su caja | `null` | Lo quita y rellena con el fondo |

**FLUX 3.1** (campo `bounding_boxes`, de 0–1): igual, salvo que para "New" se usa **`from: "target"` sin `src_bbox`** (enviar los dos da 422). Los `id` deben ser letras, dígitos y `_`, empezar por letra y tener como máximo 64 caracteres; `desc` admite hasta 1000.

Reglas:
- **Dilo dos veces:** la instrucción y la tabla deben coincidir (las adiciones y eliminaciones van en las dos).
- **Ancla con filas *Keep*** lo que no debe moverse.
- Para eliminar, nombra también lo que deja el objeto (su sombra).
- Pasa a cajas cuando: varios objetos parecidos encajan con la descripción, el cambio necesita una posición o un tamaño exactos, hay que mover un objeto sin alterarlo, quitar uno concreto o fijar otros.
- Si la imagen no se generó con cajas, la documentación sugiere pedir a un modelo de visión que liste los elementos con sus cajas.
- Caso de 3.1 documentado: **localizar un cartel a otros idiomas** reutilizando las cajas de texto (`from: "target"`) y anclando el resto.

---

## 6. FLUX 3 Video: `POST /v1/flux-3-video`

### 6.1 Modos (`mode` es obligatorio)

| `mode` | Qué hace | Campo obligatorio | Duración |
|---|---|---|---|
| `t2v` | Texto a vídeo | — | 5–20 s o `auto` |
| `i2v` | Imágenes fijadas como fotogramas (inicial, inicial + final, keyframes) | `keyframes` | 5–20 s o `auto` |
| `v2v` | Continúa un clip desde sus últimos fotogramas | `start_video` (mp4 de hasta 50 MB y 15 s) | **5–15 s** |
| `draft_enhance` | Renderiza a calidad completa un borrador previo | `draft_cache` | Lo fija el borrador |

Campos comunes:
- `prompt`.
- `aspect_ratio`: `auto`, `21:9`, `2:1`, `16:9`, `4:3`, `1:1`, `3:4`, `9:16`, `9:21`.
- `duration`.
- `resolution`: `hd` por defecto, `fhd`, `qhd` y `uhd`. Las tres últimas son **la misma generación pasada por un upsampler**, así que el plano no cambia.
- `generate_audio`: true por defecto.
- `draft`: bool.
- `safety_tolerance`: 0–4.
- `version`: `latest`.
- `user`.

**No hay `seed` ni webhook**, y el esquema es estricto: un campo extra da 422.

**`keyframes`:** un string (fotograma inicial), una lista (2 = inicial y final; 3 o más se reparten a partes iguales y **exigen `duration`**) o pares `[segundos, imagen]` en orden, por ejemplo `[[0, img], [4.5, img], [10, img]]`. Admite PNG, JPEG o WebP. Envía siempre `duration` explícita con 2 o más keyframes.

**v2v:** la salida es **solo el tramo nuevo** (para unirlo, concatenar con ffmpeg). Con `aspect_ratio: "auto"` hereda el encuadre.

**Borrador (recomendado para iterar):** con `draft: true` se obtiene un hd rápido por ~1/3 del precio y un bundle `draft_cache`. Después se envía `{"mode":"draft_enhance","draft_cache":"<.bin en base64>","resolution":"fhd"}`, que reproduce **exactamente** el mismo plano. Un render nuevo directo sería otra toma distinta.

### 6.2 Dimensiones entregadas (siempre a 24 fps)

| Ratio | hd | fhd | qhd | uhd |
|---|---|---|---|---|
| 16:9 | 1280×704 | 1920×1088 | 2560×1440 | 3840×2176 |
| 9:16 | 704×1280 | 1088×1920 | 1440×2560 | 2176×3840 |
| 1:1 | 960×960 | 1440×1440 | 1920×1920 | 2880×2880 |
| 4:3 | 1088×800 | 1632×1216 | 2176×1632 | 3264×2432 |
| 21:9 | 1440×608 | 2176×928 | 2912×1248 | 4352×1856 |

La latencia es de varios minutos por vídeo y el límite es de 5 vídeos concurrentes por organización.

### 6.3 Prompting de vídeo
- **Dirige la escena**, no describas objetos: acción, movimiento, cámara, atmósfera y **cómo suena**.
- **Cuenta los beats** ("Three keys strike…, A pause. Then…"); la documentación llama a esto "the load-bearing trick".
- Escribe la imperfección de lo mecánico ("stiff even steps, a faint mechanical tremor").
- Un término de encuadre, uno de movimiento y una acción clara. `low tracking shot` funciona; `low aerial handheld orbit push-in` normalmente no.
- Vocabulario de los ejemplos: wide / medium / close-up / extreme macro, locked-off, slow dolly in, push-in, drift, tracking, handheld follow, crane down, aerial, overhead, POV, time-lapse, shallow/deep DOF.
- Formatos de prompt:
  - una frase (`[camera] shot of [subject] [action] in [environment]`);
  - prosa larga;
  - campos etiquetados (Camera shot / Subject + action / Lighting + palette / Motion / Style);
  - por tiempos (`0.0–1.5s — …`);
  - *schema* multiplano: Core summary / Scene por plano / Subject description idéntica / Dynamic narrative con tiempos / Audio por plano / Style and color.
- **Multiplano en una generación:** `SHOT ONE: … HARD CUT. SHOT TWO: …`, como máximo 2–3 planos. Los planos deben diferir mucho, sobre todo en escala, y compartir **una sola idea de audio** ("One music bed across all shots").
- **Película con varios clips:** pega la misma *world bible* (lugar, paleta, luz, gradación) **palabra por palabra** en cada prompt, con un motivo musical común y un beat por plano.
- **i2v:** describe **el movimiento, no la escena**; repetir lo que ya se ve invita a reinventarlo. Abre con "The video begins exactly on the provided image…". Con inicial y final, usa fotogramas emparentados (mejor una generación y una edición) y la cámara quieta para que la transformación sea el único movimiento.
- **v2v:** nombra primero lo que muestran los últimos fotogramas y continúa los sonidos ya presentes ("the clockwork ticking continues unbroken").
- **Audio.** Capas: Speech, Ambience, Effects y Music, con fuentes concretas.
  - Diálogo **entre comillas** y con un hablante visible (habrá lipsync) o con la indicación `voiceover`/`narration`. Sin ella, la cita puede salir como **texto en pantalla**.
  - Añade siempre `No on-screen text, no subtitles`.
  - "says exactly once, … These are the only words" evita repeticiones.
  - El bloqueo de idioma ("speaks entirely in Spanish, every word in Spanish, native accent") evita que traduzca al inglés.
  - Dirige la voz con persona, registro, grabación ("close and dry"), entrega y un límite ("no announcer delivery").
  - No pidas silencio: nombra la fuente, o escribe "No music".
  - Un clip de 5 s solo admite una frase corta.

### 6.4 Precios de vídeo (bfl.ai, por segundo de salida)

| Modo | hd | fhd | qhd | uhd | Borrador |
|---|---|---|---|---|---|
| t2v / i2v | $0.15 | $0.24 | $0.28 | $0.41 | $0.06 |
| v2v | $0.21 | $0.27 | $0.31 | $0.45 | $0.12 |

⚠️ Las notas de versión del 10-9-2026 daban qhd/uhd a $0.40/$0.80 (t2v/i2v) y $0.65/$0.95 (v2v). Las tablas de la web actual son más bajas; manda el `cost` que devuelve la API.

**FLUX 3 Max** solo existe en fal.ai, con cuenta y facturación de fal, y no en api.bfl.ai.

### 6.5 ⚠️ El Cookbook usa otro contrato
Los notebooks del Cookbook usan `/v1/flux-3-preview-high`, sin `mode`, con resoluciones 480p/720p y campos `reference_images`, `reference_video` (recast), `grounding` y `webhook_url`, que **no existen** en el esquema de `/v1/flux-3-video`. "Omni Reference" figura como "soon". Usa el Cookbook solo como fuente de técnicas de prompting.

---

## 7. FLUX Tools (endpoints especializados)

| Herramienta | Endpoint | Campos clave | Límites | Precio |
|---|---|---|---|---|
| **Erase** | `/v1/flux-tools/erase-v1` | `image`, `mask` (**blanco = borrar**, mismo tamaño exacto), `dilate_pixels` 0–25 (10 por defecto; 15–20 en bordes suaves), `seed`, `output_format` (png por defecto) | Entrenado a ~1 MP, proporciones de 1:2 a 2:1. Sin prompt. Motor FLUX.2 Klein 9B | $0.03 el 1.er MP, después $0.004/MP |
| **Outpainting** | `/v1/flux-tools/outpainting-v1` | `input_image`, `width`, `height` (≥64, **≤4 MP**), `reference_offset_x/y` (null = centrado), `auto_crop`, `mode` `high`/`fast`, `prompt` (experimental), `disable_pup` | `fast`: solo base64 y relación máxima de 8:1. Sin webhook ni seed | $0.10/MP |
| **Deblur** | `/v1/flux-tools/deblur-v1` | `image` (≤4 MP), `seed`, `output_format` | Sin prompt. Hacerlo **antes** de ampliar, extender o exportar | $0.03 el 1.er MP, después $0.004/MP |
| **VTO** | `/v1/flux-tools/vto-v2` (v1 igual con ≤2 MP) | `prompt`, `person`, `garment` (un solo campo: varias prendas en un lienzo, por ejemplo una cuadrícula 2×2) | v2: entradas ≤4 MP; más grandes se reducen a ~1 MP | $0.0375 el 1.er MP, después $0.005/MP |
| **Video Edit [fast]** | `/v1/flux-tools/video-edit-v1` | `video` (≤15 s, ≤50 MiB, lado ≥160 px, ≥17 fotogramas), `prompt` (1–4096) | Salida a 24 fps y **≤720p**; conserva duración y audio. Sin máscaras ni extensión | $0.03/s |
| **Video Upscale** | `/v1/flux-tools/video-upscale-v1` | `input_video` (≤20 s, ≤2560×1440, 50 MB), `upscale_factor` 1.5–3 (2 por defecto), `creativity` 0 (preciso) / 1 (creativo, por defecto), `prompt` | Salida de ~14,4 MP/fotograma (⚠️ 13,75 según la OpenAPI). Conserva el audio | $0.035 (preciso) / $0.05 (creativo) por MP·s (⚠️ las notas de versión decían 0.07/0.10) |

Prompt recomendado para VTO: `The person of image 1, maintaining exactly their face and pose, wearing the {descripción concisa de cada prenda} of image 2.` Si la prenda viene puesta en otra modelo, describe solo lo que se quiere probar.

Edición de vídeo:
- El prompt describe **un cambio** ("Remove the orange bucket.").
- Para añadir algo, di dónde va y cómo es ("Add a tall white lighthouse with a red lantern room … to the right of the boats").
- Un cambio por petición; para un segundo cambio, se reenvía el resultado.
- El diálogo nuevo debe caber en el tiempo del que sustituye.

Flujos recomendados:
- **Imagen:** Deblur → Erase/Outpainting → ampliar/exportar.
- **Vídeo:** Video Edit (sale a ≤720p) → Video Upscale (como último paso; 720p × 3 = 4K).

Legado (FLUX.1, no recomendado): `flux-pro-1.0-fill` (máscara: blanco o alfa transparente = rellenar; `steps`, `guidance`) y `flux-pro-1.0-expand` (píxeles por lado, de 0 a 2048).

---

## 8. Recetas para el estudio (interiorismo y arquitectura)

Los ejemplos de las guías de casos de uso **se generaron con FLUX.2**. La documentación no confirma que valgan para FLUX 3, pero son técnicas de lenguaje natural que coinciden con los consejos de FLUX 3 y del servidor MCP (que usa 3.1).

- **Rediseño de una estancia:** `The room is repainted and on the floor there is rustic wooden parquet` · `Change the lighting to natural lighting, change the wall to black stone, and make the plants spill outward more`.
- **Conservar la distribución y cambiar el estilo:** `Keep the room layout and furniture positioning from image 1. Change the style to mid-century modern with warm wood tones and brass fixtures.`
- **Amueblar con productos reales:** image 1 = la estancia; images 2…n = los muebles. Usa el ejemplo "Furnish the exact room in image 1…" de §5.2 y, si la posición importa, filas con `from: "ref_image_N"`.
- **Boceto o maqueta a render:** `Transform the architectural illustration from image 1 into a fully realistic house, natural lighting, real textures for walls windows and roof, realistic landscaping around the house, accurate shadows, real materials such as wood stone and glass, … keep the proportions and layout exactly as in the illustration.` Para conservar los colores: `…while keeping the existing color palette exactly the same.`
- **Luz, clima y hora:** `Change it to Night` · `Change this to Winter` · `The street is covered in snow and decorated for Christmas`.
- **Quitar objetos:** `Remove … while keeping the rest of the image unchanged`. Si hay varios objetos parecidos, usa una fila Remove, o Erase con máscara.
- **Dar escala con personas:** `Add people throughout the auditorium from image 1, some sitting and talking, some walking between the rows, add natural motion blur to a few individuals …, keep the original structure exactly as in the image`.
- **Colores de material exactos:** `warm terracotta walls in hex #C4725A, a large L-shaped sectional sofa in deep teal hex #1B6B6F, and golden amber hex #E8A847 accent pillows`.
- **Coherencia de producto:** di qué etiquetas, formas y materiales no deben cambiar y revísalos en el resultado.
- **Lugares y edificios reales:** nombra el lugar y activa `grounding`; verifica el resultado.
- **Láminas con texto:** layout con una caja por titular o fecha (el ejemplo "MONOLITH" de 3.1 es una lámina de exposición de arquitectura).
- **Prompt en JSON** (documentado para FLUX.2): `{"scene", "subjects":[…], "style", "color_palette":["#…"], "lighting", "mood", "background", "composition", "camera":{…}}` enviado como string en `prompt`. Útil en producción para cambiar un solo campo.
- **Idioma:** la documentación dice que FLUX.2 entiende otros idiomas pero que el inglés es lo más preciso. La guía multilingüe no trae ejemplos y no hay nada específico de FLUX 3. Los prompts deben seguir en inglés y el texto que se vaya a pintar puede ir en español entre comillas.

---

## 9. Otros recursos
- **Servidor MCP oficial** (`https://mcp.bfl.ai`, con OAuth y sin API key; FLUX 3.1 por defecto). Herramientas: `generate_image` (1–8 imágenes en paralelo, con `mask`, `bounding_boxes`, `mode`, `grounding`), `generate_variations`, `vto`, `generate_video`, `enhance_video`, `upscale_video`, `edit_video`, `get_history`, `get_credits` y `list_skills`/`get_skill`. Sus consejos de prompt: sujeto al principio, describir la luz, hex, texto entre comillas, sin negativos, decir qué no cambia y `4k` para imprimir.
- **Agent Skills oficiales:** `black-forest-labs/skills` (flux-image-best-practices, bfl-api, flux-3-video y otras de vídeo).
- **Playground:** playground.bfl.ai, con el mismo precio que la API.
- **Cuenta:** Default Organization y Default Project. Roles: Administrator, Developer, Billing Manager, Viewer y Creator. Hay recarga automática de créditos (umbral mínimo de $5 y objetivo al menos $10 por encima).
- **LoRA:** se entrena sobre FLUX 3 Image Klein Base con AI Toolkit (`arch: flux3`), con 24 GB de VRAM, rank 32, lr 1e-4, `timestep_type: shift` y una palabra disparadora sin significado. **No está documentado cómo usar un LoRA de FLUX 3 por la API** (solo para FLUX.2 [klein]).

---

## 10. Implicaciones para FLUX Studio (comparando el código actual con la documentación)

| Tema | Estado en la app (5-12-2026, tras revisar el código) | Según la documentación |
|---|---|---|
| FLUX 3.1 Image | ✅ Ya estaba hecho en otra rama (`funny-fermat-wnknps`) y se ha integrado | Máscara, `bounding_boxes`, `mode`, 1–16 MP, png |
| Máscara real en «Rellenar»/«Editar» | ✅ Ya estaba (con 3.1) | `mask` bloquea los píxeles negros exactos |
| Grounding | ✅ Ya estaba: bool en FLUX 3, `off`/`auto`/`force` en 3.1 | |
| Coordenadas de las cajas | ✅ Ya estaba: 0–1000 en el prompt (FLUX 3), 0–1 en `bounding_boxes` con `from: "target"` (3.1) | |
| `result.prompt` | ✅ Ya estaba: se guarda y se muestra como «prompt expandido» | |
| Coste | ✅ El del envío ya estaba; **añadido** el coste liquidado del polling | `cost` en el envío y en la respuesta final |
| Klein | ✅ **Añadido** como tercer modelo, con semilla, pasos y PNG | ~5× más barato, sin grounding ni `match_input` |
| Tamaño exacto (`width`/`height`) | ✅ **Añadido** en los tres modelos, con los límites de cada uno | Manda sobre proporción y resolución |
| Vídeo `qhd`/`uhd` | ✅ **Añadido**, también en el render final del borrador | Desde el 10-9-2026 |
| Continuar vídeo | ✅ **Corregido**: duración de 5 a 15 s | El esquema limita `v2v` a 15 s |
| `prompt` en vídeo | ✅ **Corregido**: se envía siempre en t2v/i2v/v2v | Campo obligatorio en el esquema |
| Polling | ✅ **Corregido**: 503 con estado final, `No Card Generated`, motivos de moderación | §2.2 y §2.3 |
| Guía del asistente y mejorador | ✅ 3.1 ya estaba; **añadidas** las diferencias de Klein y los consejos de vídeo que faltaban («exactly once», idioma del diálogo, nombrar la fuente del sonido, 2–3 planos con escalas distintas) | |

---

## 11. Contradicciones y lagunas detectadas
1. Caducidad de `result.sample`: 1 h (páginas de FLUX 3/3.1), 10 min (guía de integración), ~2 h (vídeo).
2. `grounding`: en FLUX 3 es bool activado por defecto; en 3.1 es enum con `off` por defecto.
3. Formato de las cajas: FLUX 3 usa 0–1000 en el prompt con `from: null`; 3.1 usa 0–1 en un campo con `from: "target"`.
4. Precios de vídeo y de Video Upscale: las notas de versión no coinciden con la tabla actual de bfl.ai.
5. `v2v`: una página dice 5–20 s, pero el esquema y las notas dicen como máximo 15 s.
6. `safety_tolerance`: las guías dan rangos de 0–4/0–5 y la OpenAPI 0–6 (el máximo depende de la política de la organización).
7. El Cookbook de vídeo usa otro endpoint y otros campos.
8. Video Upscale: la salida máxima es 14,4 MP o 13,75 MP según la página, y la duración de más de 20 s se rechaza o se recorta.
9. Erase: la guía dice solo base64 y png/jpeg; la OpenAPI acepta también URL y webp.
10. VTO: la guía dice que basta con person + garment, pero `prompt` es obligatorio.
11. Los ejemplos de casos de uso están hechos con FLUX.2. Faltan los ejemplos multilingües y no se explica el fondo transparente.
12. La página "Migrate from FLUX.2" está enlazada pero no existe.
