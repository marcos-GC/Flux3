# Estudio de la documentación de fal.ai: selección por texto en «Separar en capas»

**Fuentes:** https://docs.fal.ai (cola, autenticación, errores, archivos) y las páginas de API de cada modelo en https://fal.ai/models (`fal-ai/sam-3/image`, `bytedance/seedream/v5/pro/layerize`, `bytedance/seedream/v5.5/layerize`). Leídas el **5 de diciembre de 2026**.
**Para qué:** la fase 2 del compositor por capas del Collage. Con SAM 3 se piden máscaras de lo que se escribe; con Seedream Layerize, la base reconstruida y las capas ya hechas.

**Comprobado con peticiones reales el 5-12-2026** (§8): SAM 3, Seedream 5 Pro Layerize y Seedream 5.5 Layerize, a través del conector de fal.ai y con imágenes de ejemplo por URL.

Convenciones: los nombres de campos y valores van en inglés, tal como los acepta la API. ⚠️ marca algo que la documentación no aclara o que difiere del encargo. 🔬 marca lo que **no se ha podido probar con una petición real** (no había clave de fal.ai al escribir el código) y que la app resuelve de forma defensiva.

---

## 0. Lo más importante

1. **Todo va por la cola:** `POST https://queue.fal.run/<modelo>` con `Authorization: Key <clave>`. La respuesta trae `status_url`, `response_url` y `cancel_url`: **hay que usar esas URLs tal cual**, no reconstruirlas (§1).
2. **La imagen se envía como `data:` URI** dentro de `image_url`. fal lo admite, aunque lo desaconseja para archivos grandes; la subida de archivos por REST no está documentada (§2).
3. **SAM 3** devuelve máscaras (`masks[]`) y cuesta **0,005 $ por petición**. Admite un solo `prompt` por petición: la app hace una petición por objeto escrito (§3).
4. **Seedream 5 Pro Layerize** devuelve la base y hasta 16 capas PNG con caja y nombre; cobra **por capa generada** (0,03375 $ o 0,0675 $ según el tamaño). **Todo sale regenerado** por el modelo, no son los píxeles de la foto (§4).
5. **Seedream 5.5 Layerize** tiene un esquema compatible y se ofrece como tercer motor, pero ⚠️ **cobra distinto y devuelve hasta 99 capas**: la app lo limita con `max_images: 17` (§5).
6. **No hay endpoint para validar una clave.** «Probar» consulta el estado de una petición inexistente: 401 = clave no válida, 404 = clave aceptada (§1.4).

---

## 1. Cola (`queue.fal.run`)

### 1.1 Enviar

```
POST https://queue.fal.run/fal-ai/sam-3/image
Authorization: Key <clave>
Content-Type: application/json

{ …entrada del modelo… }
```

Respuesta:

```json
{
  "request_id": "…",
  "response_url": "https://queue.fal.run/fal-ai/sam-3/requests/…",
  "status_url": "https://queue.fal.run/fal-ai/sam-3/requests/…/status",
  "cancel_url": "https://queue.fal.run/fal-ai/sam-3/requests/…/cancel",
  "queue_position": 0
}
```

⚠️ Las URLs devueltas usan solo «propietario/app» (`fal-ai/sam-3`), sin la subruta del endpoint (`/image`). Construirlas a mano con la subruta devuelve **405**. `FalClient` usa siempre las devueltas.

### 1.2 Estado y resultado

- `GET status_url` → `status`: `IN_QUEUE` (con `queue_position`), `IN_PROGRESS`, `COMPLETED`. Una petición fallida también llega como `COMPLETED`, con `error` y `error_type`.
- `GET response_url` → la salida propia del modelo (o el error, con su código HTTP).
- `PUT cancel_url` → cancela. Si la petición aún estaba en cola no llega a ejecutarse.
- La app sondea cada segundo, con un máximo de 10 minutos; ante 429/502/503/504 en el sondeo espera más y vuelve a consultar, nunca reenvía.

### 1.3 Errores

- **Del modelo** (422 normalmente): `{"detail": [{"loc": ["body","image_url"], "msg": "…", "type": "image_too_small", "url": "…"}]}`. Tipos útiles: `content_policy_violation`, `image_too_small`, `image_too_large`, `image_load_error`, `file_download_error`.
- **De la petición**: `{"detail": "texto", "error_type": "request_timeout"}`.
- Clave no válida: **401** `{"detail": "invalid key credentials"}`. Sin saldo o sin permiso: 403.
- Los errores 5xx no se cobran.

`FalClient.errorDetail` lee las dos formas y `FalError` las traduce a mensajes en español.

### 1.4 Probar la clave

⚠️ fal no documenta un endpoint para comprobar una clave sin gastar. Comprobado desde fuera el 5-12-2026:

- `GET https://queue.fal.run/fal-ai/sam-3/requests/00000000-0000-0000-0000-000000000000/status` **con una clave inventada → 401** `{"detail":"invalid key credentials"}`.
- La misma petición **sin clave → 404** `{"status":"NOT_FOUND"}`.

«Probar» en Ajustes hace esa petición: 401/403 = la clave no vale; cualquier otra respuesta que no sea 5xx = aceptada. 🔬 Se da por hecho que una clave válida recibe ese mismo 404; no se ha comprobado con una clave real. Una clave aceptada puede no tener saldo: eso solo se ve al lanzar una petición.

---

## 2. Cómo se envía la imagen

- Los campos `image_url` admiten una URL pública o un **`data:` URI en base64**. La documentación de archivos dice que el `data:` URI «no se recomienda para archivos de más de unos pocos KB» por el tamaño de la petición, pero **no fija un límite**.
- La alternativa oficial es subir el archivo al almacenamiento de fal con sus SDK (JavaScript y Python). ⚠️ **El protocolo REST de esa subida no está documentado**, así que no se ha implementado: habría que copiarlo de los SDK y podría cambiar sin aviso.
- **Decisión:** la app envía la base como `data:` URI, en JPEG de calidad 0,9 (PNG si tiene transparencia) y con el lado largo ≤ 2560 px, igual que a BFL. Son del orden de 1–3 MB de petición. 🔬 Si fal rechazara ese tamaño (413), el mensaje lo dice y habría que implementar la subida.
- Las imágenes del resultado son URLs públicas del CDN (`v3b.fal.media`), disponibles al menos 7 días. Se descargan nada más terminar y **sin** enviar la clave.

---

## 3. SAM 3 (`fal-ai/sam-3/image`)

**Precio:** 0,005 $ por petición.

### Entrada

| Campo | Tipo | Por defecto | Notas |
|---|---|---|---|
| `image_url` | string | — | Obligatorio |
| `prompt` | string | — | Texto de lo que hay que segmentar. **Una sola cadena.** |
| `apply_mask` | bool | `true` | «Apply the mask on the image» |
| `return_multiple_masks` | bool | `false` | Devolver varias máscaras |
| `max_masks` | int | 3 | 1–32 |
| `include_scores` | bool | `false` | |
| `include_boxes` | bool | `false` | |
| `output_format` | `jpeg`/`png`/`webp` | `png` | |
| `point_prompts`, `box_prompts` | listas | — | Puntos y cajas (no se usan) |
| `sync_mode` | bool | `false` | No se usa |

### Salida

`masks[]` (imágenes), `image` (la imagen con la máscara aplicada), `metadata[]`, `scores[]`, `boxes[]` (`[cx, cy, w, h]` normalizados).

### Lo que no aclara la documentación

- ⚠️ **¿Una máscara por instancia o una combinada?** No lo dice; en la prueba del §8 devolvió una por objeto. La app pide `return_multiple_masks: true` y `max_masks: 8`, y trata cada máscara devuelta como un objeto distinto que el usuario puede quitar con un clic antes de separar. 🔬 Si SAM devolviera variantes de un mismo objeto en lugar de instancias, aparecerían solapadas: se descartarían a mano.
- ⚠️ **`apply_mask`** solo se describe como «aplicar la máscara sobre la imagen». La app envía `false` para recibir máscaras puras. 🔬 Por si acaso, `GrayMask.fromModelOutput` acepta las dos formas: si la imagen trae transparencia real usa el alfa; si es opaca, la luminosidad (blanco = objeto).
- ⚠️ **Resolución máxima:** no se indica. La app envía ≤ 2560 px y lleva cada máscara al tamaño exacto de la base, venga a la resolución que venga.
- **Varios objetos:** como el `prompt` es una sola cadena, «la mesa y la lámpara» se parte en «mesa» y «lámpara» (comas, «y», «and»…; hasta 8) y se hace **una petición por objeto**. El coste que se enseña es 0,005 $ × objetos.
- 🔬 **Idioma:** SAM 3 está entrenado con frases cortas en inglés. La app envía el texto tal cual; si no encuentra nada, el aviso sugiere probar en inglés.
- Una máscara que cubre más del 97 % de la imagen se descarta (no es un objeto).

### Qué hace la app con las máscaras

Entran como objetos **ya seleccionados** en «Separar en capas» y, al pulsar **Separar**, siguen el flujo de la fase 1: cada uno es una capa con los **píxeles originales** en su sitio y la base se limpia con `flux-tools/erase-v1` de BFL.

---

## 4. Seedream 5 Pro Layerize (`bytedance/seedream/v5/pro/layerize`)

**Precio:** por **capa generada**: 0,03375 $ si el área de la base es menor de 1536 × 1536 px, 0,0675 $ si es mayor. No se sabe de antemano cuántas capas saldrán: la app enseña el intervalo entre el mínimo (base + 1 capa) y el máximo (base + 16).

### Entrada

| Campo | Notas |
|---|---|
| `image_url` | Obligatorio. Entre 512 × 512 y 6000 × 6000 px, proporción entre 1:16 y 16:1, ≤ 30 MB |
| `prompt` | Opcional. Qué separar; admite etiquetas `<bbox>` |
| `image_size` | `auto` (por defecto), `auto_1K`, `auto_1.5K`, `auto_2K` |
| `output_format` | `png` |
| `watermark`, `sync_mode`, `enable_safety_checker`, `enhance_prompt_mode` | No se envían (valores por defecto) |

### Salida

`layers[]`, cada una con:

- `image` (PNG),
- `z_index` (0 = la base; después, de abajo arriba),
- `bounding_box`: `absolute` `[left, top, right, bottom]` en píxeles **de la base devuelta** y `normalized` (0–1000),
- `name`, `description`.

La base más un máximo de 16 capas.

### Lo que no aclara la documentación

- ⚠️ **Reescalado:** la base devuelta puede no medir lo mismo que la enviada (`image_size: auto`). Las cajas vienen en píxeles de esa base. `LayerSeparation.canvasRect` las lleva a nuestro lienzo en proporción y la base devuelta se remuestrea al tamaño del lienzo, de modo que las capas que ya hubiera no se mueven.
- ⚠️ **¿PNG recortado a la caja o a lienzo completo?** No lo dice. En las pruebas del §8 vienen recortados a la caja y ampliados. `LayerSeparation.isFullCanvas` lo decide por la forma: si el PNG mide lo mismo que la base y la caja es claramente menor, se coloca ocupando todo el lienzo; si no, dentro de su caja.
- El ejemplo del esquema omite `z_index`; sin él, la base es la capa sin caja y el orden es el recibido.
- **Nombres en español:** se añade «Return layer names in Spanish.» al prompt. 5 Pro lo respeta; 5.5 no (§8). Si `name` viene vacío, es largo o no está en alfabeto latino, la capa se llama «Capa N».

### Diferencia con SAM 3 que se avisa en la interfaz

Las capas y el fondo **los genera el modelo**: pueden cambiar detalles, textos o caras respecto a la foto. No hace falta Borrar (la base ya viene limpia), pero tampoco hay máscara de recorte: «Borde» y «Suavizar» no aplican a estas capas. La goma sí, y «Recuperar» devuelve lo borrado con ella.

---

## 5. Seedream 5.5 Layerize (`bytedance/seedream/v5.5/layerize`)

El esquema es compatible con el de 5 Pro, con estas diferencias:

- Añade `max_images` (2–100, por defecto 30: base + capas) y `enable_text_recognition`; no tiene `enhance_prompt_mode`.
- Las capas pueden traer `text_recognition`.
- ⚠️ **Hasta 99 capas** (no 16).
- ⚠️ **Se cobra distinto:** 0,012 $ por la imagen de entrada + 0,03 $ por **cada imagen devuelta, base incluida** (0,0405 $ si pasa de 2 610 000 px).

Se ofrece como tercer motor porque la respuesta se lee con el mismo código. Para que no cueste más de lo que se espera, la app envía `max_images: 17` (base + 16), el mismo tope que 5 Pro: entre 0,072 $ y 0,52 $ por separación a tamaño normal.

---

## 6. Diferencias con el encargo

No hay ninguna contradicción que impida hacer lo pedido. Lo que conviene saber:

1. **Seedream 5.5 no cobra «por capa» igual que 5 Pro** y devuelve muchas más capas: se ha limitado a 17 imágenes.
2. **«Hasta 16 capas PNG»** es correcto para 5 Pro, además de la base (17 imágenes en total).
3. **`data:` URI:** admitido pero desaconsejado para archivos grandes; la subida por REST no está documentada.
4. **Probar la clave:** no existe endpoint; se usa la consulta descrita en §1.4.
5. **SAM 3 por instancias y `apply_mask`:** sin aclarar en la documentación; resuelto de forma defensiva (§3).

## 7. Qué queda por comprobar con una clave real

Las pruebas del §8 se hicieron con el conector de fal.ai, que envía la imagen por URL y se autentica por su cuenta. Por eso siguen sin comprobar las dos cosas que dependen de cómo llama la app:

- Que una clave válida supera «Probar» (404 esperado).
- Que fal acepta el `data:` URI de una base de 2560 px.
- Los precios reales cobrados frente a los estimados (el conector no devuelve el coste de cada petición).

## 8. Pruebas con peticiones reales (5-12-2026)

Cuatro peticiones, con los mismos campos que envía la app.

### SAM 3 (`fal-ai/sam-3/image`)

Imagen de ejemplo de la documentación (una camioneta, 1800 × 1200), `prompt: "wheel"`, `apply_mask: false`, `return_multiple_masks: true`, `max_masks: 8`.

- ✅ **Una máscara por objeto:** devolvió 4 máscaras, una por rueda visible, cada una con su caja distinta (puntuaciones 0,95 · 0,95 · 0,91 · 0,88).
- ✅ **Formato de la máscara:** PNG en grises de un canal (0 y 255), opaco, **del mismo tamaño que la imagen enviada**. Es el caso «luminosidad» de `GrayMask.fromModelOutput`.
- `image` es la primera máscara repetida (con `apply_mask: false`).
- ⚠️ `scores` y `boxes` vienen ordenados de mayor a menor puntuación y **no siempre en el orden de `masks`**: `metadata[].index` dice a qué máscara corresponde cada uno (en la prueba, la tercera puntuación era de la máscara 3). La app no usa las puntuaciones para nada, así que no afecta.

### Seedream Layerize (5 Pro y 5.5)

Imagen de ejemplo de la documentación (843 × 461).

- ✅ **La respuesta se lee con el código de la app:** `layers[0]` es la base (`z_index: 0`, sin caja ni nombre) y después las capas con `z_index` creciente. `width` y `height` de las imágenes vienen `null`; hay además un campo `images` con las mismas imágenes.
- ✅ **La base se reescala:** con `image_size: auto` devolvió 1376 × 752 (5 Pro) y 1385 × 757 (5.5) para una entrada de 843 × 461. Las cajas vienen en píxeles de esa base, como se suponía; la app las lleva a su lienzo en proporción.
- ✅ **Las capas vienen recortadas a su caja, pero ampliadas:** el PNG tiene la proporción de su caja y más resolución (995 × 333 para una caja de 509 × 171). No vienen a lienzo completo. Colocando cada PNG dentro de su caja se reconstruye la imagen original (diferencia media de 7–12 niveles sobre 255, frente a 17–60 desplazándola 12 px o sin la capa). Es lo que hace la app.
- Dentro del PNG puede haber margen transparente: la caja no siempre ciñe el contenido.
- ✅ **5 Pro respeta el prompt:** con «only the main subject, as a single layer» devolvió la base y una sola capa, con nombre corto en español («Sujeto principal de la obra»).
- ❌ **5.5 no devuelve los nombres en español:** tanto con «Return layer names in Spanish.» como con «Return name and description in Spanish.» devolvió en `name` una descripción larga en chino (igual que `description`). La app ya no usa esos nombres: si no son cortos y en alfabeto latino, la capa se llama «Capa N» (`LayerSeparation.layerTitle`).
- ✅ `max_images` de 5.5 se respeta (3 y 4 en las pruebas).
