# Estudio de Nano Banana 3 (Google) y propuesta de integración en FLUX Studio

**Fuentes** (leídas el **8 de diciembre de 2026**):

- Guía para desarrolladores: https://cloud.google.com/blog/topics/developers-practitioners/devs-guide-to-nano-banana-3
- Precios: https://cloud.google.com/model-garden/pricing
- Guía de prompting: https://cloud.google.com/blog/products/ai-machine-learning/ultimate-prompting-guide-for-nano-banana
- Documentación de la API de Gemini (REST): https://aistudio.google.com/docs/image-generation.md.txt y https://ai.google.dev/api/interactions-api

Convenciones: los nombres de campos y valores van en inglés, tal como los acepta la API. ⚠️ marca algo que la documentación no aclara. 🔬 marca lo que **no se ha podido probar con una petición real**, porque al escribir esto no había clave de Google.

---

## 0. Lo más importante

1. **Modelo:** `gemini-nano-banana-3`. Se usa con la **API Interactions** (`POST …/v1beta/interactions`). `generateContent` también sigue funcionando.
2. **Hay dos formas de entrar.** La que encaja con la app es la **API de Gemini con clave** (`x-goog-api-key`, de AI Studio): es el mismo esquema que BFL y fal, con la clave en el Llavero. La vía Vertex / «Gemini for business» pide un proyecto de Google Cloud y tokens OAuth, y solo compensa para usar Cloud Storage (8K grandes) o la facturación de empresa (§1).
3. **Es síncrono:** la petición devuelve la imagen en la misma respuesta, sin cola ni sondeo como en BFL o fal. En 4K, 8K, capas y SVG hay que esperar **300 s o más**.
4. **Precio por imagen (estándar):** 1K ≈ **0,034 $**, 2K ≈ **0,05 $**, 4K ≈ **0,113 $**, 8K ≈ **0,34 $**. Cada imagen de referencia cuesta ≈ 0,0017 $. **Batch y Off-peak cuestan la mitad**, y Priority un 80 % más. **No hay Flex** (§3).
5. **Lo nuevo que más le sirve a la app:**
   - edición con **máscara binaria** (encaja con «Editar» y «Pintar y rellenar»);
   - **fondo transparente** real;
   - **separación en capas** (alternativa a Seedream en el Collage);
   - **escalado a 4K y 8K**;
   - **SVG con capas y texto editable**;
   - **edición conversacional** con `previous_interaction_id`;
   - **hasta 14 referencias**;
   - **búsqueda web y de imágenes**.
6. **Recomendación:** no lo metas como «un modelo más» en el selector, sin más. Conviene integrarlo como **segundo proveedor** detrás de las herramientas que ya existen, y que cada herramienta use el motor que mejor lo hace. Hay que hacerlo **en tres fases** (§6).

---

## 1. Acceso y autenticación

### 1.1 API de Gemini con clave (recomendada para la app)

```
POST https://generativelanguage.googleapis.com/v1beta/interactions
x-goog-api-key: <clave>
Content-Type: application/json
Api-Revision: 2026-05-20

{ "model": "gemini-nano-banana-3", "input": [ {"type": "text", "text": "…"} ], … }
```

- La clave se crea en AI Studio (https://aistudio.google.com → *Get API key*). Para usar el modelo, el proyecto de esa clave necesita **facturación activada**. ⚠️ La documentación no dice si hay nivel gratuito para Nano Banana 3.
- El 8K solo funciona en `v1beta`. Los valores van con **K mayúscula** (`1K`, `2K`, `4K`, `8K`).
- `Api-Revision` fija el formato de la API. La app debe enviarlo siempre, para que un cambio de Google no rompa nada sin avisar.
- **Encaje en la app:** una cuenta más en `KeychainService` (`googleAccount`), un campo en Ajustes y un botón «Probar» que haga una petición barata. Lo mismo que se hizo con fal.

### 1.2 Vertex AI / Gemini for business

- SDK: `genai.Client(enterprise=True, project=…, location="global")`, con `aiplatform.googleapis.com` activada.
- Necesita un **token OAuth** de corta duración, sacado de una cuenta de servicio o de `gcloud`. En una app de Mac eso supone guardar un JSON de cuenta de servicio y firmar JWT, o pedir inicio de sesión con Google. Es bastante más trabajo.
- Ventajas: `delivery="uri"` escribe el resultado en Cloud Storage (útil con PNG de 8K de decenas de MB), Provisioned Throughput y la factura de Google Cloud.
- **Conclusión:** déjalo para más adelante, y solo si hace falta.

---

## 2. La API en detalle

### 2.1 Petición

| Campo | Valores | Notas |
|---|---|---|
| `model` | `gemini-nano-banana-3` | |
| `input` | texto, o lista de partes `{"type":"text"}`, `{"type":"image","mime_type","data"}`, `{"type":"video","uri"}` | Imágenes en PNG, JPEG, WEBP, HEIC o HEIF. También admite vídeo (YouTube o Files API) y PDF. |
| `response_format` | `{"type":"image", mime_type, aspect_ratio, image_size, background}` | Para pedir también texto (razonamiento) se pasa una lista con el formato de texto y el de imagen. |
| `aspect_ratio` | `1:1 3:2 2:3 3:4 4:3 1:4 4:1 4:5 5:4 1:8 8:1 9:16 16:9 21:9` | Sin él, decide el modelo. La guía de prompting menciona también proporciones libres, como `2:1`. ⚠️ |
| `image_size` | `1K` (por defecto), `2K`, `4K`, `8K` | 1K y 2K son nativos. 4K y 8K salen por escalado. Un tamaño exacto `WxH` va en `generation_config.image_config.image_size`, sin `aspect_ratio`. |
| `background` | `auto`, `opaque`, `transparent` | `transparent` garantiza alfa real. Necesita PNG o `mime_type` sin indicar. |
| `generation_config.thinking_level` | `minimal`, `medium` (por defecto), `high` | No se puede desactivar. El razonamiento se cobra como texto de salida. |
| `generation_config.thinking_summaries` | `auto`, `none` | Resúmenes del razonamiento. Pueden mostrarse mientras se espera. |
| `generation_config.image_config.task` | `upscale`, `svg_layering` | |
| `…image_config.person_generation` | `allow_all`, `allow_adult`, `allow_none` | |
| `…image_config.prominent_people` | `allow`, `block` | |
| `tools` | `[{"type":"google_search","search_types":["web_search","image_search"]}]` | |
| `previous_interaction_id` | id de la interacción anterior | Sigue editando sin volver a subir las imágenes. |

### 2.2 Respuesta

- Hay que leer `steps[]`. Los pasos `model_output` traen bloques `content[]`, y los de tipo `image` traen `data` en base64 y `mime_type`.
- La separación en capas devuelve **varias imágenes** en el mismo paso: el fondo y las capas RGBA.
- El SVG con capas devuelve un bloque `image/svg+xml` y otro en PNG o JPEG.
- Con búsqueda, hay un paso `google_search_result` con `search_suggestions`. **Es obligatorio mostrarlas** en la interfaz.
- La interacción trae `id`, para encadenar la siguiente, y `status` (`completed` o un error de contenido).
- ⚠️ 🔬 La documentación no muestra una respuesta JSON completa. No queda claro cómo viene el uso de tokens, que permitiría calcular el coste exacto, ni cuánto tiempo guarda Google las interacciones para `previous_interaction_id`. Hay que comprobarlo con una petición real antes de escribir el decodificador definitivo.

### 2.2.1 Comprobado con una petición real (8-12-2026)

Petición: `POST /v1beta/interactions` con la clave en `x-goog-api-key` y `Api-Revision: 2026-05-20`. Generó 1K en 3:2 con `thinking_level: minimal` y `response_format` como objeto `{"type":"image", …}`.

- **Acceso:**
  - la clave de AI Studio da acceso a `gemini-nano-banana-3` y la facturación funciona (`service_tier: "standard"`);
  - el listado de modelos (`GET /v1beta/models`) lo muestra como «Nano Banana 3», versión 3.0, con `thinking: true`;
  - en `supportedGenerationMethods` solo anuncia `generateContent`, `countTokens` y `batchGenerateContent`, pero Interactions funciona igual.
- **Tiempo:** **8 s** en total en 1K.
- **Resultado:** PNG RGB de **1248×832** (3:2), de unos 2 MB.
- **Respuesta (JSON):**

  ```
  { "id": "v1_…", "object": "interaction", "model": "gemini-nano-banana-3",
    "status": "completed", "service_tier": "standard", "created": "…", "updated": "…",
    "usage": { "total_input_tokens": 69, "total_output_tokens": 1120,
               "output_tokens_by_modality": [{"modality":"image","tokens":1120}],
               "total_thought_tokens": 361, "total_cached_tokens": 0,
               "total_tool_use_tokens": 0, "total_tokens": 1550, … },
    "steps": [
      { "type": "thought", "signature": "<base64>" },
      { "type": "model_output",
        "content": [ { "type": "image", "mime_type": "image/png", "data": "<base64>" } ] } ] }
  ```

- **El coste exacto se puede calcular** con `usage`:
  - entrada × 1,50 $/M;
  - (`total_thought_tokens` + salida de texto) × 7,50 $/M;
  - salida de imagen × 30 $/M.

  Esta prueba costó ≈ 0,0001 + 0,0027 + 0,0336 = **0,036 $**. El razonamiento añade un 8 % aunque sea `minimal`.
- ⚠️ **La firma del razonamiento (`steps[0].signature`) pesa unos 4,9 MB**, casi el doble que la propia imagen: la respuesta entera fueron 7,6 MB. Consecuencias para la app:
  - decodificar en streaming o, como mínimo, fuera del hilo principal;
  - **no guardar la firma** en el `.json` del historial;
  - para encadenar ediciones, usar `previous_interaction_id`, que no requiere reenviar la firma.

### 2.2.2 Seguir editando y máscara (comprobado el 8-12-2026)

**Seguir editando (`previous_interaction_id`)**

- **Prueba:** cambiar la mesa de centro por una de travertino, con cláusula de conservación, 1K, `minimal`.
- **Resultado:** **9,5 s** y 0,038 $. La imagen anterior **se cobra como entrada** (1140 tokens, ≈ 0,0017 $), aunque no se reenvía.
- **Calidad:** solo cambió la mesa. En el tercio superior, la diferencia media fue de 0,7 niveles sobre 255, sin ningún píxel con más de 20 de diferencia.
- **Conservación:** la interacción de 20 minutos antes seguía guardada y se podía recuperar con `GET /v1beta/interactions/{id}`. ⚠️ Sigue sin saberse cuánto dura en total: la app debe reenviar la imagen si el id ya no existe.

**Máscara**

- **Petición:**
  - **imagen base:** PNG de 1248×832 con `annotations: [{"type":"image_metadata","reference_type":"base_image"}]`;
  - **máscara:** PNG en escala de grises del mismo tamaño, con `reference_type: "mask"`;
  - **`response_format`:** sin tamaño ni proporción.
- **Resultado:** **9,4 s** y 0,039 $. La imagen base y la máscara cuentan como 2240 tokens de entrada. Sale al mismo tamaño que la base.
- **Fuera de la máscara no es una copia exacta:**
  - el 52 % de los píxeles son idénticos y la diferencia media es de 0,6;
  - el 0,11 % de los píxeles cambia más de 10 niveles, en el borde de la máscara.
- **Dentro de la máscara:**
  - respetó la forma del sofá, la luz y los objetos que tapaban parte de la zona (cuenco y jarrón);
  - los cojines se volvieron algo más rosados, aunque el prompt pedía mantenerlos beige.
- ⚠️ **Conclusión para la app:** al recibir el resultado, hay que **volver a pegar solo la zona de la máscara** (con un borde suavizado) sobre la imagen original. Así lo no editado conserva los píxeles exactos. Es lo mismo que ya se prevé para bases de más de 2K (§6.2).

### 2.3 Límites

- **Referencias:** hasta **14**: 10 de objeto y 4 de personaje. La app ahora mismo limita a 10.
- **Tamaño de la petición:** unos 14 MB de imágenes en bruto, que son unos 20 MB de cuerpo en base64. La app tiene que reducir las referencias con `ImageEncoder` antes de enviarlas.
- **Máscara:**
  - tiene que ser **PNG** (con JPEG devuelve 400) y medir exactamente lo mismo que la imagen base;
  - blanco = se edita, negro = se conserva, y hace falta al menos un píxel blanco;
  - la base debe ser **opaca**, de 512×512 como mínimo y de **2K como máximo**, con proporción de hasta 8:1;
  - en cada turno va una máscara y una `base_image`, más referencias sin etiquetar si se quiere.
- **Escalado:**
  - entrada de 16 a 16 384 px por lado y como mucho 8192×8192 en total, con proporción entre 1:8 y 8:1;
  - para llegar a 8K hay que partir de una imagen de unos 2K o más;
  - no necesita prompt y no cambia el contenido.
- **SVG con capas:** no admite herramientas (búsqueda) ni `previous_interaction_id`.
- **Procedencia:** todo resultado lleva **SynthID** invisible y **Content Credentials C2PA**. Conviene decírselo al usuario, porque afecta a las entregas a clientes.

---

## 3. Precios (Google Cloud, estándar, región global)

Tarifas por millón de tokens: entrada **1,50 $**, salida de texto o razonamiento **7,50 $**, salida de imagen **30 $**.

| Salida | Tokens | Estándar | Batch / Off-peak (‑50 %) | Priority (+80 %) |
|---|---|---|---|---|
| 1K (≈1 MP) | 1120 | 0,034 $ | 0,017 $ | 0,060 $ |
| 2K (≈4 MP) | 1680 | 0,050 $ | 0,025 $ | 0,091 $ |
| 4K (≈16 MP) | 3780 | 0,113 $ | 0,057 $ | 0,204 $ |
| 8K (≈67 MP) | 11340 | 0,340 $ | 0,170 $ | 0,612 $ |
| Cada imagen de entrada | 1120 | 0,0017 $ | | |

- **Cada capa** de la separación en capas y del SVG se cobra como una imagen aparte.
- **Búsqueda:** 5000 consultas al mes gratis, sumando todos los modelos Gemini 3 y 4. A partir de ahí, 14 $ por cada 1000.
- El razonamiento (`thinking_level`) suma tokens de texto a 7,50 $ el millón. Con `high`, el coste por imagen sube un poco.
- **Comparación con otros modelos de Google:**
  - Nano Banana 2.1 cuesta lo mismo.
  - Nano Banana 2 cuesta 0,067 $ en 1K y 0,15 $ en 4K.
  - Nano Banana Pro cuesta 0,134 $ en 1K/2K y 0,24 $ en 4K.
  - **Nano Banana 3 es el más barato de la familia en calidad alta.**
- **Comparación con la app:** Klein cuesta 0,009 $ en 1K. Nano Banana 3 no sustituye a Klein para borradores en volumen, pero sí compite con FLUX 3/3.1 en edición y texto.
- ⚠️ Los precios de la API de Gemini con clave (AI Studio) pueden diferir un poco de los de Cloud. Hay que comprobarlos en https://ai.google.dev/pricing antes de mostrarlos en la app.

---

## 4. Cómo hay que escribir los prompts (diferente a FLUX)

Esto tiene que ir a una guía propia, como `FluxGuide`, para que el asistente y el mejorador de prompts escriban distinto según el motor.

- **Escenas narrativas, no listas de palabras clave.** Fórmula: `[sujeto] + [acción] + [lugar/contexto] + [composición] + [estilo/especificaciones]`.
- **Toda edición lleva una «cláusula de conservación».** Ejemplo: «Keep the architecture, lighting, rug and camera angle unchanged. Change nothing else.»
- **Fórmulas por tarea:**
  - **Editar:** `[cambio] + [objetivo] + [material/color] + [conservar]`.
  - **Boceto anotado:** `[imagen anotada] + [qué significa cada marca de color] + [quitar las marcas] + [conservar]`.
  - **Máscara:** `[base] + [máscara del mismo tamaño] + [referencia de producto] + [qué rellena la zona] + [conservar]`.
  - **Recorte transparente:** `[sujeto] + [aislado sobre fondo transparente] + [borde/margen] + [regla de reconstrucción]`. No hay que mencionar suelos ni peanas, porque compiten con la transparencia.
  - **Capas:** `[descompón] + [fondo limpio reconstruido] + [capas con nombre] + [reconstruir lo oculto] + [conservar posición y tamaño exactos]`. Usa `thinking_level: high`.
- **Para señalar qué tocar,** usa posición («la lámpara de la izquierda»), número de imagen («image 2») o color de marca («rodeado en rojo»).
- **Elige el control más ligero:**
  - con el prompt basta para cambiar color o material;
  - un boceto sirve para indicar dónde va algo;
  - la máscara es para cuando el producto, la cara o la composición no pueden moverse.
- **Texto en la imagen:** cada cadena va **entre comillas** y con su función (titular, dato, botón). Hay que nombrar la tipografía. Para que el texto quede editable se pide «layered» y «editable text», y sale un SVG.
- **Colores en HEX** (`#C86D49`), no «rojo corporativo».
- **Negativos solo para exclusiones limpias,** como «no logos, no watermarks, no extra text» o «no ceiling lights». Si no, la frase va en positivo.
- **Flujo recomendado por Google:**
  - borradores en 1K o 2K;
  - variantes a 1 o 2 saltos de un «máster» nítido;
  - **escalar al final**;
  - en edición encadenada, un cambio por turno, siempre con cláusula de conservación.
- **Para el estudio (interiorismo y arquitectura),** la guía usa ese tipo de ejemplos: retapizar un sofá conservando lámpara y cámara, o colocar sanitarios en multiturno conservando las ventanas. Es justo el uso de la app.

---

## 5. Qué aporta frente a lo que ya hace la app

| Necesidad en la app | Hoy | Con Nano Banana 3 | ¿Merece la pena? |
|---|---|---|---|
| Generar con referencias | FLUX 3.1 (10 refs) | 14 refs con papeles (objeto/personaje), búsqueda web e imagen | **Sí**, como modelo alternativo en el Estudio |
| Editar con máscara | FLUX 3.1 `mask` | Máscara binaria + referencia de producto | **Sí**. Comparar calidad; base ≤2K |
| Edición encadenada | Reenvía la imagen cada vez | `previous_interaction_id`: consistencia larga, sin resubir | **Sí**: «seguir editando» |
| Recortes / stickers | No hay | `background: transparent` real | **Sí**: opción nueva barata (0,034 $) |
| Separar en capas (Collage) | fal: Seedream Layerize (0,034–0,068 $/capa) | Capas RGBA alineadas (0,034–0,05 $/capa), sin cuenta de fal | **Sí**, como tercer motor |
| Escalar | No hay escalado de imagen (Ampliar = outpaint) | `task: upscale` a 2K/4K/8K sin cambiar contenido | **Sí**: herramienta «Escalar» |
| Texto editable | No hay | SVG con capas y texto vivo | Más adelante, para láminas y paneles |
| Borradores en volumen | Klein (0,009 $) | 0,034 $ (0,017 $ en Batch) | **No**: Klein sigue siendo mejor |

---

## 6. Propuesta de integración (la forma inteligente)

### 6.1 Arquitectura

- **Ahora mismo,** `ImageModel` está atado a BFL: `var endpoint: BFLEndpoint` se usa en unas 17 partes y la seguridad (`SafetyTolerance`) depende del endpoint. Meter Nano Banana 3 como un `case` más obligaría a llenar todo de excepciones.
- **Propuesta en FluxCore:**
  - `GoogleClient.swift`, parecido a `FalClient`: URLSession con timeout de 360 s, cabeceras `x-goog-api-key` y `Api-Revision`, errores traducidos al español (`GoogleError`: 400 con máscara no PNG, 403 sin facturación, 429 límite, `status` de contenido bloqueado).
  - `NanoBananaRequest.swift`: tipos `Encodable` para `input`, `response_format` y `generation_config`, y `Decodable` para `steps` y `content`. Son puros y se pueden probar en `Tests/FluxCoreTests` como el resto. Así pasan el CI de macOS sin clave.
- **Cambios en `ImageModel`:**
  - añadir `provider` (`.bfl` / `.google`) y convertir `endpoint` en opcional, o sacar a un protocolo las capacidades que ya existen (`supportsMask`, `supportsGrounding`, `aspectRatios`, `resolutions`…);
  - el nuevo caso `.nanoBanana3` rellena esas capacidades con sus propios valores: proporciones, `1K…8K`, «Razonamiento» en vez de «Calidad/Rápido», sin semilla y sin `safety_tolerance`, que pasa a ser `person_generation`.
- **`AppState.runJob`:** hoy asume el envío y sondeo de BFL. Hace falta una rama síncrona: el estado «en curso» dura hasta que llega la respuesta. La cancelación anula la `URLSessionTask`. ⚠️ Google cobra igual si ya estaba generando.
- **Historial:** el `.json` de cada resultado guarda además `provider`, `interaction_id`, `thinking_level` y el coste estimado. `reuse()` ya funciona por modelo.
- **Gasto:** se calcula con la tabla del §3, o con el uso de tokens si la respuesta lo trae (🔬). Se suma como ya se hace con `addFalSpend`, pero en un contador «Google».

### 6.2 Fases

**Fase 1: Nano Banana 3 en el Estudio (lo mínimo útil)**

- Clave de Google en Ajustes, con «Probar».
- Nano Banana 3 en el selector de modelo:
  - texto a imagen y edición con referencias (hasta 14);
  - proporción, tamaño 1K/2K/4K y razonamiento minimal/medium/high;
  - búsqueda web (mostrando las sugerencias, como exige Google).
- Guía de prompting propia para el asistente y el mejorador (§4).
- Aviso de SynthID/C2PA y del precio estimado antes de generar.
- Pruebas de codificación y decodificación en FluxCore.

**Fase 2: lo que FLUX no hace**

- «Fondo transparente» como interruptor en Generar.
- Herramienta **Escalar** (2K/4K/8K):
  - el 8K, solo si la imagen tiene 2K o más; si no, primero se escala a 2K;
  - guardar el PNG directamente al disco.
- **Editar** y **Pintar y rellenar** con máscara de Nano Banana 3, reutilizando `MaskRenderer`:
  - si la base pasa de 2K, se reduce, se edita y se vuelve a componer solo la zona de la máscara sobre la original. Así lo no editado conserva los píxeles exactos.
- **Seguir editando**, que encadena `previous_interaction_id` desde la tira de resultados:
  - si la interacción ha caducado (🔬), reenvía la imagen sin que el usuario lo note.

**Fase 3: extras**

- «Separar en capas» del Collage con Nano Banana 3 como tercer motor, junto a Seedream Pro y 5.5.
- Exportar a **SVG con capas** (láminas y paneles con texto editable).
- Lotes con **Batch API** al 50 % para tandas de variantes no urgentes.
- Vertex AI, solo si hace falta Cloud Storage o la facturación de empresa.

### 6.3 Antes de escribir código: comprobaciones con una clave real

1. Que la clave de AI Studio da acceso a `gemini-nano-banana-3` y qué cuota tiene.
2. La forma exacta de la respuesta: `steps`, `usage` y `status`.
3. Cuánto dura una interacción para `previous_interaction_id`.
4. El tiempo real de 1K, 4K, 8K y capas, para ajustar timeouts y la barra de progreso.
5. Calidad frente a FLUX 3.1 en 5 o 6 casos reales del estudio: retapizado, cambio de materiales, encaje de producto con máscara, texto en paneles y escalado.

Con una clave de Google, estas comprobaciones se pueden hacer en minutos con `curl`, antes de tocar la app.


## 7. Lo que se ha integrado en la app (8-12-2026)

La integración está hecha siguiendo la propuesta del punto 6, con estos ajustes tras más pruebas reales:

- **Motor Flux / Nano Banana** en la barra lateral. Con Nano Banana funcionan Generar, Editar y Collage; las herramientas propias de FLUX se apagan.
- **Generar:** 1K, 2K y 4K, proporciones de Nano Banana, hasta 14 referencias, modo Rápido (`thinking_level: minimal`) o Calidad (`medium`), búsqueda en Google opcional y fondo transparente.
- **Editar con cajas:** se usa el mismo prompt con filas JSON de FLUX 3 más una frase que explica el orden de las coordenadas (`[ymin, xmin, ymax, xmax]` de 0 a 1000). Comprobado: coloca el objeto en la caja y conserva el resto.
- **Editar pintando:** se envía la máscara (`base_image` + `mask`) y, como fuera de la máscara la imagen no vuelve idéntica píxel a píxel, la app pega solo la zona pintada sobre la foto original.
- **Límite de la máscara, comprobado:** con una imagen de 2560 px la API responde 400; con 2048 px funciona. También da 400 si con máscara se pide `image_size`. Por eso, con máscara, la imagen se envía con el lado largo ≤ 2048 px y sin tamaño ni proporción.
- **Separar en capas (Collage):** una sola petición con `thinking_level: high`, respuesta de texto + imagen y un prompt estricto. Sin la proporción de la imagen y sin el «no centrar ni agrandar», los objetos vuelven recentrados y ampliados (primera prueba, inservible); con ellos, vuelven alineados en el lienzo completo (segunda prueba: fondo + 4 capas RGBA, 114 s, 0,30 $). El modelo devuelve además una lista JSON con el nombre en español de cada capa. La foto se estira a la proporción admitida más parecida antes de enviarla y las capas se estiran de vuelta, para que caigan exactamente en su sitio.
- **Coste:** se calcula con el consumo de tokens que devuelve cada respuesta y se muestra en dólares, aparte de los créditos de BFL.
- **Escalar (dentro de Editar):** botón «Escalar» en la barra de Editar, con `image_config.task: upscale` y sin prompt. Ofrece solo los tamaños que agrandan de verdad la imagen abierta (2K, 4K u 8K; el 8K pide partir de unos 2K) y la envía con el lado largo ≤ 4096 px. El resultado entra como una versión más. Comprobado con la API a 2K (13,5 s y 0,05 $); 4K y 8K no se han probado todavía con peticiones reales.
- **Búsqueda con imágenes:** comprobada con la API (12,6 s).

Queda para más adelante: seguir editando con `previous_interaction_id`, capas en SVG, peticiones por lotes a mitad de precio y acceso por Vertex AI.
