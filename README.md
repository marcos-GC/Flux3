# FLUX Studio

App para Mac (macOS 14 o superior) que usa la API de Black Forest Labs (**FLUX 3.1**, **FLUX 3** y **Klein**) para generar y editar imágenes y vídeos, y, como segundo motor, **Nano Banana 3** de Google para generar, editar y separar imágenes en capas. Pensada para el estudio: se trabaja en una sola pantalla, con la imagen en grande, las herramientas a la izquierda y los resultados en una tira a la derecha.

## Instalar y actualizar

Funciona en cualquier Mac con macOS 14 o superior, con Apple Silicon o con Intel.

### Con instalador (doble clic, recomendada)

1. Descarga **Instalar-FLUX-Studio.pkg**: https://github.com/marcos-GC/Flux3/releases/download/ultima/Instalar-FLUX-Studio.pkg
2. Haz doble clic sobre él y pulsa **Continuar → Instalar** (pide la contraseña del Mac).
3. La primera vez, macOS puede decir que no puede abrir el instalador, porque no está firmado con un certificado de pago de Apple. Cierra el aviso, ve a **Ajustes del Sistema → Privacidad y seguridad**, baja hasta el final y pulsa **«Abrir igualmente»**. Solo hace falta con el instalador: la app ya se abre sin avisos.

FLUX Studio queda en **Aplicaciones** y en el **Launchpad**. **Para actualizar, descarga el instalador otra vez y ábrelo**: cierra y sustituye la versión anterior y conserva los ajustes, el historial y la API key.

### Con Terminal (sin avisos)

Abre la app **Terminal**, pega esta línea y pulsa ↩:

```
curl -fsSL https://raw.githubusercontent.com/marcos-GC/Flux3/claude/flux-studio-macos-app-afvdnk/install.sh | bash
```

Descarga la última versión, la copia a **Aplicaciones** y la abre. Para actualizar, pega la misma línea otra vez.

### Arrastrando (imagen .dmg)

1. Descarga **FLUX-Studio.dmg**: https://github.com/marcos-GC/Flux3/releases/download/ultima/FLUX-Studio.dmg
2. Ábrelo y arrastra **FLUX Studio** a la carpeta **Aplicaciones**.
3. La primera vez macOS la bloqueará. Para permitirla: **Ajustes del Sistema → Privacidad y seguridad**, baja hasta el final y pulsa **«Abrir igualmente»**.

## Primeros pasos

1. Abre **Ajustes** (rueda dentada, abajo a la izquierda, o **⌘,**). Mientras no haya clave, el Estudio te lo recuerda con un botón **Abrir Ajustes**.
2. Pega tu API key de Black Forest Labs (https://dashboard.bfl.ai → API Keys) y pulsa **Guardar en el Llavero**.
3. Pulsa **Probar conexión**: debe mostrar tu saldo de créditos.
4. Elige la **región** (EU por defecto) y, si quieres, la carpeta de salida, los valores por defecto y la **apariencia** (Claro, Oscuro o Sistema).
5. La primera vez que generes algo, macOS pedirá permiso para que FLUX Studio lea la clave del Llavero. Escribe **la contraseña de tu Mac** (no la API key) y pulsa **Permitir siempre**. Tras instalar una versión nueva, macOS lo pregunta una vez más: es normal.

## Cómo se usa: el Estudio

```
┌────────┬──────────────────────────────────────────┬────────┐
│ Motor  │                                          │ + Abrir│
│ Nuevo  │                                          │ filtro │
│ Generar│                                          │        │
│ Editar │                                          │        │
│ Collage│          IMAGEN SELECCIONADA             │  ▒▒▒   │ ← en curso (✕ cancela)
│ Probad.│          (en grande, proporción real)    │  img   │ ← seleccionada
│ Vídeo  │                                          │  img   │
│ ────   │              prompt · modelo             │  img   │
│ Asist. │                                          │   …    │
│        │  ┌────────────────────────────────────┐  │  TIRA  │
│ BIBLIOT│  │ caja del prompt y sus opciones     │  │  DE    │
│ Histor.│  └────────────────────────────────────┘  │RESULT. │
│ Ajustes│        (fija en la parte inferior)       │        │
└────────┴──────────────────────────────────────────┴────────┘
```

- **Izquierda:** arriba, el **motor** (F o el plátano, ver «Motor: FLUX o Nano Banana»). Después, **Nuevo** (⌘N) empieza de cero: quita la imagen seleccionada, el prompt y las referencias (si hay algo escrito, pregunta antes). Debajo, las herramientas en este orden: **Generar, Editar, Collage y Vídeo**, y tras una línea, el **Asistente**. **Borrar, Ampliar, Enfocar y Probador están dentro de Editar:** al entrar en Editar, la barra estrecha de encima de la caja empieza con **Editar · Borrar · Ampliar · Enfocar · Probador** para pasar de uno a otro (cada uno usa su propia API de BFL, más barata que editar con el modelo de imagen). El menú Herramientas las sigue teniendo todas con **⌘1…⌘8** (Generar, Editar, Collage, Vídeo y después Borrar, Ampliar, Enfocar, Probador). Todas trabajan sobre la **imagen seleccionada** y al cambiar de una a otra se conserva lo escrito. Con un vídeo seleccionado, las herramientas de imagen se desactivan y **Vídeo** se abre en el modo que encaja (imagen → Imagen a vídeo; vídeo → Continuar).
- **Centro:** la imagen seleccionada, con su prompt debajo. En la parte de abajo de la caja del prompt, las opciones (modelo, proporción, resolución, cantidad, ajustes…) son **solo iconos**: al pasar el ratón, una nube dice qué es cada uno y qué valor tiene elegido. Encima de la caja de cada herramienta hay una **barra de acciones**, igual y del mismo ancho en todas las pantallas (solo iconos; al pasar el ratón sale una nube pequeña con el nombre de cada uno): **Original**, **Antes / Después** (compara con la imagen de la que sale), **Reutilizar**, **Como referencia**, **A vídeo**, **Enviar al asistente**, **Finder** y **Más**; con un vídeo, **Continuar**, **Editar** y **Escalar**. El **zoom** y **Recortar** están en horizontal arriba a la derecha.
- **Derecha:** la tira con **todo lo que has generado**, también en días y sesiones anteriores, con lo más nuevo arriba y separado por días (Hoy, Ayer, fecha). No se vacía al pulsar **Nuevo**. Un clic abre la imagen en grande; **↑ / ↓** pasan a la anterior o la siguiente y **⌘⌫** manda la seleccionada a la Papelera de macOS (se puede recuperar). Arriba, un filtro: **Todo**, **Favoritas** (las marcadas con la estrella) o **Esta sesión**. Lo que se está generando aparece como un hueco animado con su estado y una **✕** para cancelar solo ese trabajo; si falla, el hueco se queda con el motivo y los botones **Reintentar** y **Descartar**.
- **Avisos que no interrumpen:** los errores salen arriba a la izquierda como tarjetas que se cierran con ✕ (con **Reintentar** o **Abrir Ajustes** cuando toca), sin bloquear la ventana. Si la app está en segundo plano cuando termina un trabajo, salta el icono del Dock y llega una notificación de macOS.
- **Encadenar:** si sigues en la imagen de la que sale un resultado, el resultado queda seleccionado, así que puedes generar → editar → borrar algo → ampliar sin salir de la pantalla.
- **Trabajar sin esperar:** mientras algo se genera puedes pulsar **Nuevo** (⌘N), abrir otra imagen, cambiar de herramienta o lanzar otra petición (también en Editar, Borrar, Ampliar…). Lo que estaba en marcha sigue por detrás y aparece en la tira al terminar.
- **Volver al original:** después de editar, el botón **Original** (⌘↑) vuelve a la imagen de antes de editar, sin buscarla. Está en la barra de Editar y bajo la imagen en las demás herramientas. Las ediciones siguen en la tira.
- **Copiar y pegar:** ⌘C copia la imagen seleccionada (el archivo y la imagen). ⌘V pega una imagen copiada aquí, en el Finder o en otra app (también capturas) y pregunta si quieres **editarla** o **usarla como referencia**. Las que no tienen archivo se guardan en «Pegadas», dentro de la carpeta de salida. Si estás escribiendo y has copiado texto, ⌘V pega el texto como siempre.
- **Antes / Después en todas las pantallas:** debajo de la imagen (Generar, Borrar, Ampliar, Enfocar, Probador), en la barra de Editar y en la barra de Collage (foto base frente al collage). Si la imagen no sale de otra, el botón aparece desactivado.
- **Zoom y recorte en todas las pantallas:** arriba a la derecha, en horizontal (también en Borrar y Ampliar, sobre el lienzo de pintar o ampliar), y en las barras de Editar y Collage, están **− / + / Ajustar** y **Recortar**. En Borrar y al pintar en Editar el zoom ayuda a pintar la máscara con precisión; en Ampliar se recorta la imagen de partida, no el lienzo ampliado. Zoom con ⌘ + rueda o pellizco; con zoom, dos dedos (o arrastrar, en Generar) desplazan la imagen. Al recortar, mueve el recuadro o sus esquinas, elige proporción si quieres (Libre, 1:1, 4:5, 16:9…) y pulsa **✓** (↩) o **✕** (Esc). El recorte se guarda como imagen nueva en la tira, con **Antes / Después** frente a la original, que no cambia. En Collage se recorta el collage aplanado.
- **Comparar dos fotos:** ⌘-clic en una miniatura de la tira (o clic derecho → «Comparar con la imagen en grande») la compara con la que tienes en grande, con la cortinilla. «Intercambiar» cambia los lados y **Esc** termina. En Editar, **Antes / Después** compara cada edición con la imagen de la que sale.
- **Selección estable:** si mientras tanto has pasado a otra imagen, el resultado no te la cambia: aparece en la tira con la etiqueta **Nuevo** y un aviso arriba, **«Listo · Ver»**.
- **Generar con una imagen seleccionada:** la caja del prompt muestra un selector, **«Con la imagen seleccionada:»**, con tres opciones: no usarla (imagen nueva), **editarla** (el prompt describe el cambio) o usarla como **referencia**. Se recuerda lo elegido y ya no se pregunta en cada generación.
- **El prompt se queda:** después de generar, el texto sigue en la caja (seleccionado, así que escribir lo sustituye) para iterar sin reescribirlo. **Reutilizar** avisa con un **Deshacer** si sustituye algo que tenías escrito.
- **Menús y atajos:** menú **Herramientas** (⌘1…⌘8, Historial ⌘Y, Prompts ⇧⌘P) y menú **Imagen** (Abrir ⌘O, anterior/siguiente, Original ⌘↑, Como referencia ⇧⌘R, Favorita ⇧⌘F, Finder y Papelera ⌘⌫).

### Arrastrar imágenes desde el Finder

Al arrastrar una imagen sobre la pantalla aparecen dos zonas:

- **Editar esta imagen** (izquierda): se abre en grande y directamente en **Editar**.
- **Usar como referencia** (derecha): se añade a la caja de **Generar** como «image 1», «image 2»… (hasta 10).

### Modelo de imagen: FLUX 3.1, FLUX 3 o Klein

El chip del modelo (en la barra de **Generar**, **Editar** y **Collage**, o en **Ajustes → Modelo de imagen**) elige entre **FLUX 3.1 Image** (por defecto), **FLUX 3 Image** y **FLUX 3 Image Klein** (unas 5 veces más barato, para borradores y ediciones en volumen). Es una sola elección para toda la app y, al cambiarla, se reajusta todo solo:

| | FLUX 3.1 Image | FLUX 3 Image | Klein |
|---|---|---|---|
| Proporción | Auto, **Como la imagen 1** y 15 fijas | Auto y 15 fijas | Auto y 15 fijas |
| Resolución | Auto, 1–16 MP, 1K/2K/4K, HD/Full HD/QHD/4K UHD y, al editar, **Como la original** | 768, 1K, 1,5K, 2K, 4K y, al editar, Como la original (≤4 MP) | 768, 1K, 1,5K, 2K, 4K (sin «Como la original») |
| Tamaño exacto | 0,25–16,8 MP, lado ≥177 px | 256–6256 px por lado, ≤16,8 MP (4 MP con referencias) | Igual que FLUX 3, desde 64 px |
| Modo | **Calidad** o **Rápido** («Ajustes» de la barra) | — | **Semilla** y **pasos** (1–16) |
| Consulta en internet | Desactivada, **Automática** (por defecto en la app) o Siempre | Activada o no | No tiene |
| Editar con regiones | Cajas en el campo `bounding_boxes` (coordenadas 0–1, hasta 32) | Cajas como filas JSON dentro del prompt (0–1000) | Como FLUX 3 |
| Editar pintando | La zona pintada va como **máscara**: lo de fuera queda idéntico píxel a píxel | Edita y pega solo lo pintado sobre la foto | Como FLUX 3 |
| Formato | JPEG o PNG (según el formato por defecto de Ajustes) | Lo elige el modelo | JPEG o PNG |

El **tamaño exacto** (en «Ajustes» de la barra de Generar) manda sobre proporción y resolución; si no cumple los límites del modelo se avisa y no se envía. Con Klein y una **semilla** fija, el mismo prompt da la misma imagen, así que se puede cambiar una palabra y comparar; **Reutilizar** recupera la semilla.

Las opciones que no existen en el modelo nuevo pasan a su equivalente más cercano (p. ej. 1,5K → 2 MP; «Como la original» se mantiene). El botón **Mejorar** y el **Asistente** usan la guía de prompting del modelo elegido. **Reutilizar** recupera también el modelo con el que se hizo la imagen.

### Motor: FLUX o Nano Banana

Arriba del todo, en la barra lateral, hay dos píldoras: **FLUX** (de Black Forest Labs) y **Nano Banana** (Nano Banana 3, de Google). Eligen el motor de toda la app:

- **Con FLUX** todo funciona como siempre, con el modelo de FLUX que tuvieras (3.1, 3 o Klein).
- **Con Nano Banana** funcionan **Generar**, **Editar** y **Collage**. Las herramientas que solo existen en FLUX (Vídeo, Borrar, Ampliar, Enfocar y Probador) quedan apagadas, y al pasar el ratón dicen por qué. Al volver a FLUX se recupera el modelo y los ajustes que había.

Lo que cambia con Nano Banana 3:

| | Nano Banana 3 |
|---|---|
| Clave | La suya, de Google (Gemini): **Ajustes → Nano Banana 3 de Google**. Se crea en aistudio.google.com/apikey, con facturación activada |
| Resolución | 1K, 2K o 4K |
| Proporción | Auto, 1:1, 3:2, 2:3, 4:3, 3:4, 5:4, 4:5, 16:9, 9:16, 21:9, 4:1, 1:4, 8:1 y 1:8 |
| Referencias | Hasta 14 |
| Modo | Rápido (casi sin razonar) o Calidad (planifica antes de dibujar) |
| Consulta en internet | Interruptor: busca en Google texto e imágenes. Empieza apagada |
| Fondo transparente | Sí (en «Ajustes» de Generar): devuelve un PNG con el objeto recortado, listo para el Collage |
| Editar pintando | Envía la máscara y, del resultado, pega solo lo pintado sobre tu foto: fuera no cambia ni un píxel |
| Editar con cajas | Las cajas van dentro del prompt, como en FLUX 3 |
| Escalar | En la barra de **Editar**: sube la imagen abierta a 2K, 4K u 8K sin cambiar lo que se ve (unos 0,05 $, 0,12 $ y 0,34 $). El 8K pide partir de unos 2K; el resultado queda como una versión más, con Antes / Después |
| Separar en capas | En el Collage: fondo reconstruido y una capa por objeto, en su sitio |
| No tiene | Semilla, tolerancia de seguridad ni tamaño exacto (los controles se esconden) |
| Precio | Se paga a Google: unos 0,03 $ por imagen a 1K, 0,05 $ a 2K y 0,11 $ a 4K. El gasto aparece en dólares bajo «Gastado» |

El botón **Mejorar** y el **Asistente** usan la guía de prompts de Nano Banana 3 mientras esté elegido (escenas contadas con frases completas, decir qué se conserva al editar).

### Herramientas

| Herramienta | Para qué | Qué haces |
|---|---|---|
| **Generar** | Imágenes nuevas con FLUX 3.1, FLUX 3 o Klein | Modelo, prompt, referencias (hasta 10), proporción, resolución, 1–4 imágenes; en «Ajustes», modo (calidad/rápido, FLUX 3.1), semilla y pasos (Klein), tamaño exacto, tolerancia y «Consultar referencias en internet». Siempre crea una imagen nueva: la seleccionada no se envía (para cambiarla, **Editar**; para usarla de guía, **Como referencia**). ⌘↩ genera. |
| **Editar** | Cambios precisos (réplica de *Precise Editing* de BFL) | Escribe un cambio para toda la imagen o arrastra sobre ella para dibujar **regiones**, cada una con su instrucción, su imagen de referencia y su tipo (Editar, Nuevo, Mover, **Quitar**, Proteger). **Quitar** elimina lo que hay en la caja (y su sombra) y rellena con lo que había detrás. **Duplicar caja** (⌘D) en la tarjeta de la región añade otra caja con la misma instrucción y la misma referencia, para poner lo mismo en varios sitios (p. ej. el mismo aplique en varias paredes) sin repetir la región; cada copia se mueve y se redimensiona por separado y se quita con su ✕. **⌘Z / ⇧⌘Z** deshacen y rehacen los cambios en las regiones y en lo pintado. Con **Pintar** o **Polígono** (en la barra de encima) marcas a mano la zona que debe cambiar y solo cambia eso: ver «Editar: caja o pintar». Cada resultado empieza limpio para la edición siguiente; ver «Una edición detrás de otra». La imagen de referencia de una región también se puede **arrastrar** a su tarjeta (desde la tira, el Historial o el Finder) o **pegar con ⌘V** con la tarjeta abierta; las referencias extra se pueden arrastrar a «Añadir referencia». En **Resolución** está también **Como la original** (`match_first_image` en FLUX 3.1, que es lo que propone por defecto; `match_input` en FLUX 3, hasta 4 MP): la edición sale del mismo tamaño que la foto. «Ver prompt» enseña el texto exacto que se envía y deja editarlo; en FLUX 3.1 enseña también las cajas (`bounding_boxes`), que van aparte. La barra de encima es solo de iconos (modos Editar · Borrar · Ampliar · Enfocar, original, deshacer, caja, pintar, polígono, añadir región, ocultar regiones, quitarlas todas, descargar, comparar, versiones, recortar); al pasar el ratón, una nube pequeña dice el nombre de cada uno. Mientras hay ediciones en marcha, la caja de abajo enseña su estado y un botón **Cancelar**. Zoom con ⌘ + rueda o pellizco; desplazamiento con espacio + arrastrar. |
| **Borrar** | Quitar objetos | Con **Marcar**, pinta en violeta lo que sobra y pulsa ↑. **Desmarcar** solo quita pintura violeta si te has pasado (no borra nada de la imagen). También: deshacer ⌘Z, invertir y limpiar. «Ampliar máscara» suaviza el borde. |
| **Ampliar** | Outpainting: extender la imagen | Elige la proporción del lienzo o los píxeles, arrastra la imagen dentro del lienzo y, si quieres, describe la zona nueva. |
| **Enfocar** | Quitar desenfoque (el *deblur* de BFL) | Pulsa generar. |
| **Probador** | Vestir a una persona con una prenda | La persona es la imagen seleccionada; añade la prenda y descríbela en inglés. |
| **Vídeo** | FLUX 3 Video | Texto a vídeo, Imagen a vídeo (1–10 fotogramas clave, con segundos opcionales), Continuar (5–15 s), Editar y Escalar vídeo. Resolución HD, Full HD, **2K** o **4K** (al pasar el ratón se ve el precio por segundo). **Borrador rápido** para probar barato y luego «Renderizar a calidad final» en Full HD, 2K o 4K (antes de una hora). |

**Tolerancia de seguridad:** controla lo estricta que es la moderación de BFL (0 = muy estricto). No cambia el estilo. Va de 0 a 4 en FLUX 3, 3.1 y Klein y en Vídeo, y de 0 a 5 en Borrar, Ampliar, Enfocar y Probador.

### Editar: caja o pintar (inpainting con máscara)

En **Editar** hay tres formas de decir dónde va el cambio, y se eligen en la barra de encima de la caja:

| Marcar con | Qué haces | Qué pasa fuera de lo marcado | Úsalo para |
|---|---|---|---|
| *(nada)* | Escribes el cambio en la caja | El modelo decide; a «Como la original» conserva lo que no toca | Cambios generales: luz, estilo, ambiente |
| **Caja** | Arrastras una caja y escribes su instrucción en la tarjeta | La caja guía la colocación; luz, sombras y reflejos se adaptan alrededor | Añadir, quitar o mover objetos; varios cambios a la vez |
| **Pintar** o **Polígono** | Pintas la zona y escribes en la caja qué quieres en ella | **Idéntico, píxel a píxel** | Cambiar un material o una superficie sin tocar nada más |

Al elegir **Pintar** (pincel) o **Polígono** (icono del pentágono), arrastrar sobre la imagen pinta en violeta en vez de dibujar cajas, y la caja de texto pasa a pedir «Qué quieres en la zona pintada». Las regiones de «Caja» se guardan pero no se envían mientras pintas (y al revés): se envía lo que ves.

- **Pincel** o **Polígono.** Con el polígono, cada clic es una esquina unida a la anterior con una línea recta; clic en el primer punto, **↩** o «Cerrar forma» lo cierran, **Esc** lo descarta y ⌘Z quita la última esquina. **Desmarcar** quita pintura (con el polígono recorta, por ejemplo, el hueco de un jarrón sobre la mesa). **Invertir** cambia todo menos lo pintado y **Limpiar** lo quita todo. Pincel y polígono se pueden combinar.
- **Deja sitio.** Lo nuevo, con su sombra y su reflejo, tiene que caber dentro de lo pintado. Para poner tazas sobre una balda, pinta la balda **y el hueco de encima**. Si la zona es muy estrecha, la app lo avisa. Si lo nuevo tiene que salirse de lo pintado, usa **Caja**.
- **Referencias.** «Añadir referencia» pone la imagen de lo que quieres en la zona pintada (el material, el objeto).
- **Ajustes:** además de modo, tolerancia y consulta en internet, **Ampliar zona** y **Suavizar borde** (por defecto 6 y 12 px para una foto de unos 2000 px; se ajustan al tamaño real). Para un cambio de material con bordes nítidos (una mesa), baja ambos a 0–4 px; si se nota la costura, súbelos.

**Con FLUX 3.1** la zona pintada se envía como **máscara** (blanco = puede cambiar, negro = se conserva idéntico, con un borde gris estrecho para fundir). El prompt sigue el patrón de la documentación: «Inside the painted mask in image 1: …» y «Keep everything outside the mask completely unchanged». **Suavizar borde** es la franja gris (mejor estrecha: una ancha deja «fantasmas»).

**Con FLUX 3 y Klein**, que no aceptan máscara, la app hace lo mismo que un flujo de inpainting de ComfyUI en dos pasos: envía la foto entera con un prompt de edición que señala la caja de la zona pintada («Ver prompt» lo enseña) y del resultado **solo pega lo que hay dentro de la zona pintada** sobre tu foto original, con el borde suavizado. Cuesta lo mismo que una edición normal.

Antes esto era la herramienta **Rellenar**; ahora está dentro de Editar, con las mismas versiones, «Antes / Después» y «Ver prompt».

### Una edición detrás de otra

Cada versión guarda lo suyo: la instrucción, las regiones, la zona pintada y las referencias.

- Cuando llega el resultado y pasas a él, **la caja queda limpia**: sin texto, sin regiones y sin pintura, lista para la edición siguiente.
- Si quieres repetir o retocar la edición anterior sobre el resultado, pulsa **Recuperar la edición anterior**.
- Si vuelves a la imagen de la que sale (**Original**, ⌘↑, o las flechas de versión), ahí sigue la edición que la produjo, para corregirla y volver a lanzarla.

### Copiar prompts y «Prompts guardados»

- **Copiar y pegar prompt y parámetros:** clic derecho en una foto → **«Copiar prompt y parámetros»** (o **⌥⌘C** con la foto en grande). Luego, en la herramienta donde estés (Generar, Editar, Collage, Ampliar, Vídeo), **⌥⌘V** o clic derecho → «Pegar prompt y parámetros» pone el texto y los ajustes (resolución, proporción, tolerancia…). El texto también queda en el portapapeles para pegarlo con ⌘V donde quieras.
- **Prompts guardados** (barra lateral, icono de libros): tu biblioteca de prompts que han funcionado, con **título**, **explicación**, el prompt, sus parámetros y una miniatura. Se guardan con clic derecho en una foto → **«Guardar en Prompts guardados…»**, con el botón de libros junto a la caja del prompt («Guardar este prompt…») o con **⌥⌘S**. Desde la biblioteca: **Usar** (lo pone en la herramienta abierta), Copiar, Editar y Borrar, con buscador. El botón de libros también da acceso rápido a los últimos.
- Se guardan en «Prompts guardados», dentro de la carpeta de salida.

### Collage (montaje + «Hacer realista»)

Una capa propia de la app, por encima de FLUX: un pequeño Photoshop para montar escenas y que FLUX las convierta en una foto realista.

1. **Base:** elige una foto (por ejemplo, la librería del salón). Si tenías una imagen seleccionada, se usa como base al abrir Collage.
2. **Objetos:** añádelos con el botón **Añadir objetos** (icono de foto con +) de la barra, arrastrándolos desde el Finder o la tira, con **⌘V** o con clic derecho → «Añadir al collage». Sirven PNG recortados o fotos normales: **Quitar fondo** detecta el objeto con el recorte de sujetos de macOS (gratis, sin internet) sin borrar nada de la foto: luego puedes **agrandar o encoger el borde** (si se ha comido parte del objeto o quedan restos de fondo), **suavizarlo**, recuperar o borrar zonas concretas con **Recuperar (R)** y **Goma (E)**, **ajustar la caja al objeto** o **quitar el recorte** para volver a la foto entera. Goma y Recuperar tienen dos formas: **Pincel** (a mano, [ y ] cambian el tamaño) y **Lazo (L)**, un polígono de lados rectos para recortar con exactitud muebles, marcos o ventanas. Con el lazo, clic en cada esquina y clic en el primer punto (o ↩) para cerrarlo; **⇧** deja el lado horizontal, vertical o a 45°, **⌫** quita el último punto y **Esc** lo descarta. Elige si se borra (o recupera) **dentro** del lazo o todo lo de **fuera**: para quedarte solo con un objeto, rodéalo y «Borrar fuera». Funciona aunque la capa esté girada o en perspectiva, y cada lazo se deshace con ⌘Z.
3. **Transformar:** arrastra para mover (⇧ = recto) · **esquinas** = escalar sin deformar · **⌘ + esquina** = perspectiva · **lados** = más ancho, estrecho, alto o bajo · **círculo de arriba** = girar (⇧ = de 15 en 15°) · flechas = mover un poco.
4. **Capas:** panel a la derecha (arriba = delante): ocultar, opacidad, voltear, delante/detrás, duplicar (⌘D), quitar transformaciones y borrar (⌫). **⌘Z / ⇧⌘Z** deshacen y rehacen.
5. **Goma:** con una capa seleccionada, **Goma** (E) borra partes pintando encima y **Recuperar** (R) las vuelve a pintar; **[** y **]** cambian el tamaño del pincel y **V** o **Esc** vuelven a mover. Funciona aunque la capa esté girada o en perspectiva, y ⌘Z lo deshace.
6. **Separar en capas** (S, o el botón de los dos cuadrados de la barra): convierte objetos de la propia foto base en capas que puedes mover, girar o escalar **sin dejar hueco**. La app resalta en violeta los objetos que detecta (con el recorte de sujetos de macOS, gratis y sin internet); haz **clic** en los que quieras. Si alguno no se detecta (pasa con muebles dentro de una estancia), cambia a **Pintar** y márcalo a mano con el **pincel** o el **polígono** de Borrar; «Añadir como objeto» lo deja listo y libera el pincel para marcar otro. Con **Separar** (⌘↩):
   - cada objeto pasa a ser una capa («Objeto 1», «Objeto 2»…) **en su mismo sitio**, con su máscara como recorte: admite **Borde**, **Suavizar**, **Goma** y **Recuperar** igual que «Quitar fondo»;
   - la base se envía una sola vez a **Borrar** de BFL (`flux-tools/erase-v1`, unos 0,03 $) con la unión de las máscaras y, al volver, **la base queda limpia**: solo cambia la zona de los objetos; el resto es la foto original píxel a píxel. Mientras tanto se ve «Limpiando la base…» en el panel de capas y puedes seguir moviendo los objetos;
   - si la petición falla o la cancelas, **las capas se conservan** y la base se queda como estaba, con un aviso; «Limpiar la base», en el panel de capas, lo reintenta;
   - **Capas con Nano Banana (lo más fácil):** con el motor Nano Banana elegido aparece en la barra del Collage el botón **Capas** (el plátano). Abre «Separar en capas» ya preparado: pulsa **Separar en capas** (⌘↩) y, en 1 o 2 minutos, la foto queda dividida en un **fondo reconstruido** (sin los objetos) y **una capa por objeto**, cada una en su sitio, con su nombre y con lo que quedaba tapado redibujado. Si quieres capas concretas, escríbelas antes separadas por comas («sofá, alfombra, mesa de centro»); sin texto elige los objetos principales (hasta 8). Después cada capa se mueve, se escala, se oculta o se retoca con **Inpaint** por separado, y ⌘Z deshace la separación entera. Tu foto original queda guardada como fondo oculto. Antes de enviar se ve el coste aproximado (de 0,15 a 0,45 $ según las capas, a 1K) y al terminar, el importe real.
   - **Texto (fal.ai, opcional):** en vez de marcar, **escribe** lo que quieres separar («la mesa y la lámpara») y elige el motor. Necesita una API key de fal.ai guardada en **Ajustes**; sin ella esta parte aparece desactivada, con la explicación y un botón para ir a Ajustes, y lo demás funciona igual. Antes de lanzar se ve el **coste aproximado**.
     - **SAM 3** (por defecto, unos 0,005 $ por objeto escrito): pulsa **Buscar** y lo encontrado aparece resaltado y ya elegido; quita con un clic lo que sobre y pulsa **Separar**. Las capas conservan los **píxeles originales** y la base se limpia con Borrar, como al marcar a mano. Funciona mejor con nombres cortos, y a veces mejor en inglés («lamp»).
     - **Seedream 5 Pro** o **Seedream 5.5** (Layerize): **Separar con Seedream** devuelve de una vez la base ya limpia y hasta 16 capas, cada una en su sitio (con su nombre en Seedream 5 Pro; «Capa N» en 5.5); no hace falta Borrar. **Aviso:** las capas y el fondo los **regenera el modelo**, así que pueden cambiar detalles respecto a la foto. Se cobra por capa generada: el coste se enseña como intervalo (de unos 0,07 $ a 0,57–1,15 $ según el tamaño) porque no se sabe cuántas saldrán.
     - **Parar** cancela la búsqueda en curso.
   - **⌘Z** deshace la separación entera (vuelven la base original y desaparecen las capas) y **⇧⌘Z** la rehace. La base forma parte de deshacer: cambiar de foto base también se deshace.
7. **Inpaint en una capa o en el fondo** (I, o el botón del pincel): con una capa seleccionada se rellena **esa capa**; sin ninguna, el **fondo**. Pinta la zona con el mismo **pincel** o **polígono** de Editar (vale aunque la capa esté girada o en perspectiva), escribe qué poner y pulsa **Rellenar** (⌘↩).
   - **Solo se envía y solo cambia esa capa**: las demás ni se envían ni se tocan. Con FLUX 3.1 la zona va como máscara; con FLUX 3 y Klein se usa el mismo camino en dos pasos de Editar. En los dos casos, de lo que devuelve el modelo solo se pega la zona pintada: el resto de la capa queda idéntico y la capa no cambia de tamaño ni de sitio.
   - **Nada se destruye:** el resultado entra como **capa nueva justo encima**, llamada «Inpaint – Lámpara», y la de origen queda **oculta** (el ojo la recupera). En el fondo, la versión nueva se llama «Inpaint – Fondo» y la anterior pasa a las versiones ocultas.
   - Mientras se genera puedes seguir trabajando; el panel de capas muestra «Inpaint en marcha…».
8. **El historial son las capas:** cada operación deja la versión anterior oculta en el panel, con su **ojo**. El fondo se comporta igual: debajo de la fila del fondo aparecen sus versiones anteriores («Fondo original» tras separar, la de antes de un inpaint o de ampliar). El ojo de una de ellas la vuelve a mostrar y oculta la actual; con clic derecho se puede eliminar. Todo se guarda con el proyecto y **⌘Z** lo deshace.
9. **Ampliar el lienzo** (A, o el botón de las dos flechas): aparece un **marco** alrededor del fondo; arrastra sus lados o esquinas **hacia fuera** (o usa «+25 % por lado»), escribe si quieres qué debe aparecer y pulsa **Ampliar lienzo** (⌘↩). La app pide el lienzo nuevo a **Ampliar** de BFL (`flux-tools/outpainting-v1`, unos 0,10 $ por megapíxel; antes de lanzar se ve el tamaño y el coste). Al volver, el fondo crece, la foto anterior se conserva dentro píxel a píxel y **todas las capas siguen exactamente en su sitio**. El fondo anterior queda como versión oculta.
10. **Se guarda solo:** cada collage se guarda automáticamente en «Collages/Proyectos» (dentro de la carpeta de salida). El menú del proyecto (icono de capas, a la izquierda de la barra; su nombre sale al pasar el ratón) permite renombrarlo, abrir otro o empezar uno nuevo; al entrar en Collage sin nada abierto aparecen los últimos para seguir con ellos. La base se guarda con un nombre que cambia con la imagen (`base-xxxxxxxx.png`), así que al sustituirla o limpiarla dentro de un proyecto se escribe la nueva; los collages de versiones anteriores (`base.png`) se abren igual.
11. **Hacer realista** (⌘↩): junta el collage (se guarda en «Collages», dentro de la carpeta de salida) y lo envía al modelo elegido (FLUX 3.1, FLUX 3 o Klein) con instrucciones para mantener la composición e integrar luz, sombras y bordes. Con **Enviar fotos originales**, también van las fotos de cada objeto (hasta 9) para que respete mejor cómo son; las capas separadas de la base y las que salen de un inpaint no cuentan, porque su foto de origen ya no es lo que se ve. Puedes añadir indicaciones propias y usar **Mejorar**. El resultado aparece en la tira con **Antes / Después** frente al collage. **Mantener el fondo** (activado por defecto) evita que se mueva el punto de vista: el modelo solo puede cambiar los objetos y un margen a su alrededor (para sombras de contacto, reflejos y bordes), y fuera de esa zona se pega el collage original, píxel a píxel. En FLUX 3.1 se envía además como máscara, así que el fondo ni se toca (y van como mucho 8 fotos originales); en FLUX 3 y Klein, que no admiten máscara, el modelo repinta todo pero solo se conserva esa zona. El resultado sale del tamaño del collage. Desactívalo si quieres que cambie la luz de toda la escena o que haya sombras largas fuera del margen; entonces el encuadre puede variar algo. Las instrucciones piden siempre la misma cámara (punto de vista, altura, ángulo, focal y encuadre), sin zoom ni recortes.

**Detalles del panel de capas y de los costes:**

- **Capas:** el panel va anclado arriba y su lista aprovecha el alto de la ventana. Un clic selecciona; **doble clic cambia el nombre**; el botón derecho ofrece duplicar, ocultar, traer al frente, enviar al fondo y borrar. Al seleccionar una capa en el lienzo, la lista se desplaza hasta ella. El clic en el lienzo elige la capa que de verdad se ve en ese punto (el margen transparente de otra no la tapa).
- **Separar en capas:** las capas sacadas de la foto base entran **justo encima del fondo**, por debajo de los objetos que ya hubieras colocado. Si a un objeto detectado le falta un trozo (las patas, el armazón), elígelo y, en «Pintar», **pinta encima**: lo pintado se funde con él en vez de crear otra capa. Las capas de Seedream llegan con la caja ajustada al objeto. «Separar» se abre en el último modo usado.
- **Nombres:** las capas no repiten nombre («Coffee table», «Coffee table 2»; «Butaca copia») y las versiones del fondo tampoco («Fondo sin objetos 2»). El nombre del collage se ve en la barra, junto al menú del proyecto, desde el que también se puede mover a la Papelera.
- **Coste antes de enviar:** junto al botón de cada herramienta aparece «≈ N créditos»: el precio fijo si se conoce (Klein, Ampliar) o lo que costó la última vez esa herramienta con ese modelo. 1 crédito de BFL = 0,01 $. Ampliar cobra un mínimo de 20 créditos por petición. El gasto estimado en fal.ai se suma aparte, bajo «Gastado» en la barra lateral y en Ajustes.
- **Cancelar:** al cancelar un trabajo, un aviso dice si BFL ya lo había aceptado (y cuánto ha cobrado) o si se canceló antes de enviarse.

### Mejorar prompts con Claude (opcional)

En la caja de **Generar** y de **Vídeo** hay un botón **Mejorar** (⌘E). Envía tu idea a **Claude Haiku 5.5**, que la reescribe en inglés siguiendo las guías oficiales de prompting del modelo elegido (FLUX 3.1, o FLUX 3 también para Klein) sin cambiar lo que pediste. Con FLUX 3.1 tiene en cuenta además la consulta en internet (si nombras un lugar u objeto real y está desactivada, te lo avisa) y recomienda el modo Calidad cuando hay texto o detalle fino. Con imágenes de referencia escribe la edición como pide BFL: qué objetivo, qué cambia y en qué, y qué se conserva, con la imagen base como image 1. Debajo explica en español qué ha cambiado, y con **↶** vuelves a tu texto.

En **Editar** también está: junto a «Cambio en toda la imagen» y, con la varita pequeña, dentro de la tarjeta de cada región (Editar, Nuevo, Mover y Quitar), y junto a la descripción de la zona pintada cuando pintas. Ahí Claude escribe una instrucción corta y concreta, pensada para encajar en el prompt de edición que monta la app (sin repetir posiciones ni cajas). ⌘E mejora la región abierta o, si no hay ninguna, el cambio global.

Para usarlo, crea una API key en https://console.anthropic.com → API Keys y pégala en **Ajustes → Mejorar prompts con Claude → Guardar en el Llavero**. Pulsa **Probar** para comprobarla. Cada mejora cuesta décimas de céntimo.

### Asistente de prompts (chat con Claude)

Un chat en un panel lateral para los prompts difíciles: quitarle a una imagen el aspecto de IA, llevarla al look de otra, o pulir un prompt que no sale. Se abre con **Asistente** en la barra lateral (o **⌘L**) y usa la misma API key de Anthropic que «Mejorar».

1. **Imágenes:** pulsa **Imagen en grande**, arrastra miniaturas de la tira o del Finder al panel, o clic derecho en una foto → **Enviar al asistente**. Cada una lleva un número (**#1**, **#2**…) y un papel que puedes cambiar: *Imagen a transformar*, *Referencia de estilo*, *Referencia* o *Resultado*. Si no añades ninguna, se usa la que tienes en grande.
2. **Pide lo que quieras** o usa un atajo: **Quitar aspecto de IA**, **Llevar al estilo de una referencia**, **Mejorar mi prompt**. ↩ envía; ⌥↩ hace salto de línea.
3. **Prompts con botones:** cada prompt que propone sale en una tarjeta con **Usar en Editar** (abre la imagen a editar con ese prompt ya puesto y las demás como referencias; «Ver prompt» lo enseña), **Usar en Generar** (prompt, referencias en orden, proporción y resolución) y **Copiar**.
4. **Itera:** genera, pulsa **Imagen en grande** para enseñarle el resultado y dile qué falla. Compara y corrige cambiando una cosa cada vez.

- **Modelo:** **Sonnet** por defecto (rápido y suficiente para casi todo) y **Opus** para casos difíciles, en el selector de arriba del panel.
- **Lo que sabe de FLUX:** lleva la guía del modelo elegido. La de **FLUX 3.1 Image** sale de su documentación (leída el 5-12-2026: overview, *Edit and control*, *Bounding boxes* y la API `flux-3.1-image`): máscara, cajas, modo, consulta en internet y tamaños. La de FLUX 3 Image es la del skill del estudio, revisada con la documentación oficial de Black Forest Labs (docs.bfl.ml, leída el 1-11-2026) y sus skills oficiales: cómo escribir ediciones, quitar el aspecto de IA, transferir un estilo, citar referencias, texto, colores hex, layouts y parámetros. Con **Klein** usa la de FLUX 3 con sus diferencias (sin consulta en internet, con semilla y pasos). Puedes añadir notas propias (estilo de la casa, ópticas, trucos) en el menú del reloj → **Notas propias para la guía de FLUX…**, que crea `Asistente/guia-flux-extra.md` en la carpeta de salida; lo que escribas ahí se añade en cada conversación y tiene prioridad.
- **Conversaciones:** se guardan solas en `Asistente/` dentro de la carpeta de salida; el menú del reloj abre las recientes y el lápiz empieza una nueva.
- **Coste:** las imágenes se envían reducidas (1568 px) y la guía va en caché, así que una conversación normal con Sonnet cuesta céntimos; Opus cuesta el doble por token. Si un filtro de seguridad de Claude rechaza una petición, se reintenta sola con otro modelo.

## Dónde se guardan los archivos

Cada resultado se descarga nada más terminar (los enlaces de BFL caducan) en `~/Pictures/FLUX Studio/AAAA-MM-DD/` (en el Finder: **Imágenes → FLUX Studio**). Junto a cada imagen o vídeo hay un `.json` con el prompt, el prompt expandido por el modelo, los parámetros, el identificador de la tarea, el coste y la fecha. La carpeta se puede cambiar en **Ajustes**.

El **Historial** (barra lateral) muestra todo lo guardado, con búsqueda por prompt y filtro por modo. Desde ahí puedes abrir cualquier resultado en el Estudio (**doble clic**), reutilizar sus parámetros o moverlo a la Papelera.

## Cambiar o borrar las API keys

En **Ajustes**, pega la nueva clave y pulsa **Guardar en el Llavero**: sustituye a la anterior. **Borrar clave** la elimina. Las claves (BFL, Google, Anthropic y fal.ai) se guardan solo en el Llavero de macOS, en las entradas «FLUX Studio · API key de BFL», «FLUX Studio · API key de Google (Gemini)», «FLUX Studio · API key de Anthropic» y «FLUX Studio · API key de fal.ai». Nunca se guardan en archivos ni en el código.

La clave de **Google** es opcional: solo hace falta para el motor Nano Banana. **Probar conexión** comprueba, sin gastar nada, que Google la acepta y que ve el modelo.

La clave de **fal.ai** es opcional: solo la usa la selección por texto de «Separar en capas» del Collage. Se crea en fal.ai/dashboard/keys. **Probar** comprueba que fal la acepta sin gastar nada (no comprueba el saldo).

Si una clave queda expuesta (por ejemplo, en una captura), bórrala en dashboard.bfl.ai, console.anthropic.com o fal.ai/dashboard/keys, crea otra y guárdala de nuevo en Ajustes.

## Si algo falla

| Mensaje o síntoma | Qué hacer |
|---|---|
| «La API key no es válida» | Revisa la clave en Ajustes y pulsa «Probar conexión». |
| «No te quedan créditos» | Recarga en dashboard.bfl.ai. |
| «Moderado…» | Sube la tolerancia de seguridad (chip «Ajustes») o reformula el prompt. |
| «Límite de peticiones simultáneas» | Espera a que terminen otras peticiones; no se ha cobrado nada. |
| «BFL ha rechazado algún parámetro» | Mándale una captura a quien mantenga la app: la API cambia a menudo. |
| macOS pide la contraseña del Llavero | Escribe la contraseña del Mac y pulsa «Permitir siempre». |
| Un trabajo falla en la tira | El hueco se queda con el motivo: pulsa **Reintentar** (o **Descartar**). Los avisos de error, arriba a la izquierda, se cierran con ✕. |
| No llegan notificaciones al terminar | La primera vez que termina un trabajo con la app en segundo plano, macOS pide permiso. Si lo denegaste, actívalo en Ajustes del Sistema → Notificaciones → FLUX Studio; mientras, salta el icono del Dock. |
| «No se puede abrir» al instalar con el .dmg | Ajustes del Sistema → Privacidad y seguridad → «Abrir igualmente», o instala con la línea de Terminal. |

## Para desarrolladores

- **Swift Package** con dos módulos:
  - `FluxCore`: cliente de la API (`BFLClient`, polling con timeout y cancelación), `ImageModel` (FLUX 3, 3.1 y Klein: opciones, conversiones entre modelos y petición de cada uno), peticiones `Codable` de cada endpoint, construcción del prompt de Editar con precisión, máscara de Borrar y de Pintar y rellenar (pincel y polígono, borde suavizado y pegado sobre el original), geometría de Outpainting, guardado e historial, `PromptEnhancer` para Claude Haiku, y las guías de FLUX del Asistente. Todo con tests.
  - `FluxStudio`: interfaz SwiftUI (MVVM sencillo, `async/await`). `AppState.runJob` es el mecanismo común de todas las herramientas: cada trabajo tiene su hueco en la tira, se puede cancelar y, si falla, reintentar; `JobNotifier` avisa al terminar con la app en segundo plano.
- `docs/estudio-documentacion-bfl.md` resume la documentación de BFL usada para FLUX 3 y 3.1.
- `docs/estudio-nano-banana-3.md` es el estudio de Nano Banana 3 y lo comprobado con peticiones reales. En el código: `NanoBanana.swift` (petición, respuesta, coste por tokens y separación en capas), `GoogleClient.swift` (una llamada síncrona a `POST /v1beta/interactions`) e `ImageModel.nanoBanana3`. Los trabajos pasan por el mismo `runJob` que los de BFL, que elige el cliente según el endpoint.
- `docs/estudio-documentacion-fal.md` resume la de fal.ai usada en la selección por texto del Collage (`FalClient`: cola con sondeo y cancelación; `LayerSeparation`: peticiones de SAM 3 y Seedream Layerize, coste y geometría de las capas).
- `CollageCompositor.swift` (FluxCore) reúne las cuentas del compositor por capas: `CollageInpaint` (pegar solo la zona pintada) y `CollageExpand` (lienzo pedido, posición del fondo y desplazamiento de las capas al ampliar).
- `swift build` y `swift test` compilan y prueban el proyecto.
- `./build_app.sh` monta `FLUX Studio.app` (universal: Apple Silicon + Intel) en `~/Applications`; `./make_dmg.sh` crea `dist/FLUX-Studio.dmg` y `./make_pkg.sh` crea el instalador `dist/Instalar FLUX Studio.pkg`.
- GitHub Actions (`.github/workflows/build.yml`) compila, ejecuta los tests y comprueba que la app del instalador arranca en macOS en cada cambio. Cada cambio en la rama `claude/flux-studio-macos-app-afvdnk` publica además el `.pkg` y el `.dmg` en la release **ultima**, que es la que descarga `install.sh`.

### Comprobación contra la documentación de BFL

El 1-11-2026 se contrastaron con la referencia oficial de la API (docs.bfl.ml) todos los campos que envía la app:

- **FLUX 3 Image** (`flux-3-image`): `prompt`, `images`, `aspect_ratio`, `resolution` (también `match_input`), `safety_tolerance`, `grounding`. Correcto.
- **FLUX 3.1 Image** (`flux-3.1-image`, documentación del 5-12-2026): `prompt`, `images` (hasta 10; 9 con `mask`), `mask` (blanco cambia, negro se conserva, a la proporción de la imagen 1), `aspect_ratio` (también `auto` y `match_first_image`), `resolution` (`auto`, `1MP`–`16MP`, `1k`/`2k`/`4k`, `hd`/`fhd`/`qhd`/`uhd`, `match_first_image`), `width`/`height` (0,25–16,82 MP, lado ≥177 px, hasta 8:1), `safety_tolerance` (0–4 en la app), `grounding` (`off`/`auto`/`force`), `bounding_boxes` (1–32; `bbox`, o `from`/`src_bbox`/`tgt_bbox` en ediciones, sin `src_bbox` con `from: "target"` y con `tgt_bbox: null` para quitar), `mode` (`quality`/`fast`) y `output_format` (`jpeg`/`png`). Solo se envía lo que no es el valor por defecto. Estados nuevos: `Reasoning`, ya contemplado.
- **FLUX 3 Image Klein** (`flux-3-image-klein`, documentación del 5-12-2026): la misma petición que FLUX 3 sin `grounding` ni `match_input` (el esquema no admite campos extra), más `seed` (0–4294967295), `steps` (1–16, por defecto 16) y `output_format`.
- **FLUX 3 Video** (`flux-3-video`, revisado el 5-12-2026): resoluciones `hd`, `fhd`, `qhd` y `uhd` (también en `draft_enhance`, cuyo valor por defecto es `fhd` y no se envía); `v2v` admite 5–15 s; `prompt` se envía siempre en t2v, i2v y v2v (vacío si no hay texto), porque el esquema lo exige.
- **Sondeo** (`polling_url`): una tarea fallida que llega como 503 con JSON normal se detiene en lugar de esperar al tiempo límite; `No Card Generated` cuenta como fallo; los mensajes de moderación muestran `details["Moderation Reasons"]`; si la respuesta final trae `cost` (coste liquidado), se usa ese en el `.json` y en el contador de créditos.
- **Ampliar** (`flux-tools/outpainting-v1`): `input_image`, `width`, `height` (mínimo 64), `prompt`, `reference_offset_x/y`, `auto_crop`, `mode` (`high`/`fast`), `disable_pup`, `safety_tolerance`, `output_format`. Correcto.
- **Borrar** (`flux-tools/erase-v1`): `image`, `mask` (blanco = borrar, mismo tamaño que la imagen), `dilate_pixels` (0–25), `seed`, `safety_tolerance`, `output_format`. Correcto.
- **Separar en capas del Collage:** la base limpia usa ese mismo `flux-tools/erase-v1` con `image` (la base, lado largo ≤ 2560 px, como en Borrar), `mask` (la unión de las máscaras de los objetos, binaria y al tamaño exacto de la imagen enviada), `dilate_pixels: 16` y `output_format: png`. Del resultado solo se pega la zona de los objetos (agrandada lo que dilata Borrar y con el borde fundido) sobre la base original a su resolución. La detección de objetos es local (Vision, `VNGenerateForegroundInstanceMaskRequest`, una máscara por instancia) y no llama a ninguna API.
- **Inpaint del Collage:** la misma petición que «Pintar y rellenar» de Editar, pero con una sola imagen: la de la capa (o el fondo), con el lado largo ≤ 2560 px. Con `flux-3.1-image` lleva `mask` (blanco = cambia, al tamaño exacto de la imagen enviada) y el prompt «Inside the painted mask in image 1…»; con `flux-3-image` y Klein, el prompt de una región con la caja de lo pintado. El resultado se pega solo en la zona pintada (agrandada y con el borde fundido, como en Editar) sobre la imagen original de la capa a su resolución.
- **Ampliar el lienzo del Collage** (`flux-tools/outpainting-v1`): `input_image` (el fondo), `width` y `height` (múltiplos de 16, en píxeles de la imagen enviada), `reference_offset_x/y` (dónde queda el fondo), `prompt` opcional, `mode: high` y `output_format: png`. La documentación limita el lienzo a 4 MP: si el nuevo es mayor, el fondo se envía reducido y el resultado se lleva al tamaño del lienzo; el fondo original se pega encima en su sitio, a su resolución. Las capas se desplazan lo mismo que el fondo (comprobado con tests de geometría).
- **Selección por texto del Collage (fal.ai, documentación del 5-12-2026; detalle en `docs/estudio-documentacion-fal.md`):** cola `queue.fal.run` con `Authorization: Key …`, siguiendo las `status_url`, `response_url` y `cancel_url` devueltas (reconstruirlas con la subruta del endpoint da 405). La base va como `data:` URI (lado largo ≤ 2560 px). **SAM 3** (`fal-ai/sam-3/image`): `image_url`, `prompt` (una petición por objeto), `apply_mask: false`, `return_multiple_masks: true`, `max_masks: 8`, `include_scores`, `include_boxes`, `output_format: png`; 0,005 $ por petición. **Seedream Layerize** (`bytedance/seedream/v5/pro/layerize` y `v5.5/layerize`): `image_url`, `prompt`, `image_size: auto`, `output_format: png` y, solo en 5.5, `max_images: 17`; las cajas (`bounding_box.absolute`, en píxeles de la base devuelta) se llevan al lienzo en proporción. Probado con peticiones reales el 5-12-2026: SAM 3 devuelve una máscara en grises por objeto, al tamaño de la imagen; Seedream devuelve la base reescalada y cada capa recortada a su caja y ampliada; Seedream 5.5 devuelve los nombres en chino aunque se pidan en español, así que sus capas se llaman «Capa N». Queda sin probar el envío de la imagen como `data:` URI y el botón «Probar» con una clave válida.
- **Deblur** (`flux-tools/deblur-v1`): `image`, `seed`, `safety_tolerance`, `output_format`. Correcto.
- **Probador** (`flux-tools/vto-v2`): `prompt`, `person`, `garment`, `seed`, `safety_tolerance`, `output_format`, y la fórmula de prompt recomendada. Correcto.
- **Editar vídeo** (`flux-tools/video-edit-v1`): el campo es `video` (URL o mp4 en base64), con `prompt` de hasta 4096 caracteres. Correcto.
- **Regiones de Editar:** las filas de cajas siguen la tabla de la documentación de FLUX 3 («Edit an image box by box»): las regiones Editar y Nuevo son filas *New* (`from: null`, o la imagen de referencia de la región, con `tgt_bbox` y `desc`), Mover es una fila *Move* (caja de origen y de destino), Quitar una fila *Remove* (caja de origen y `tgt_bbox: null`) y Proteger una fila *Keep* (misma caja de origen y destino). Con FLUX 3.1 las mismas filas van en `bounding_boxes` con coordenadas 0–1 (las filas *New* llevan `from: "target"` y sin `src_bbox`), el prompt cita la foto como `<ref_image_0>` y la proporción y la resolución van a `match_first_image`, como recomienda la documentación para ediciones locales. Una región con cajas duplicadas manda una sola frase («…each of the marked areas <region_1>, <region_1_2>…») y una fila por caja, todas con el mismo `from` (la referencia va una sola vez en `images`). Las frases del prompt siguen siendo las de la herramienta oficial de Precise Editing.
