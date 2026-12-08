# FLUX Studio: instrucciones para Claude

## Todo el desarrollo, siempre en GitHub

El dueño del proyecto quiere que GitHub tenga en todo momento el estado real del desarrollo.

- La rama principal es `claude/flux-studio-macos-app-afvdnk`. Todo el trabajo termina fusionado en ella mediante pull requests.
- Empieza cada tarea desde la rama principal actualizada (`git fetch` y partir de `origin/claude/flux-studio-macos-app-afvdnk`), no desde una copia vieja.
- Haz commit y push en cuanto un cambio esté hecho, no al final de la sesión. No dejes trabajo solo en local: el contenedor se borra.
- Cuando un cambio esté listo, abre un PR contra la rama principal y vigila su CI («Compilar y probar (macOS)»): es la única forma de compilar la app, porque en la nube no hay Swift para macOS.
- Si el CI falla, corrígelo en la misma rama hasta que pase.
- No fusiones un PR sin que el dueño lo pida. Si pide fusionar con el CI aún en marcha, avísale y, si insiste, fusiona y sigue vigilando el CI de ese commit.
- Al terminar una tarea, comprueba que no queda nada sin subir (`git status`, `git log origin/<rama>..`).
