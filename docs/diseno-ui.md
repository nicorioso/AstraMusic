# Diseño de AstraMusic

## Paleta predeterminada de Gargantua
| Token | Hex | Uso |
|---|---|---|
| void | #050506 | Fondo base de la app |
| surface | #0F0D0C | Paneles (barra lateral, centro) |
| surface-raised | #1A1613 | Tarjetas, tiles, mini-reproductor |
| surface-hover | #241E19 | Hover y selección |
| divider | #2B231C | Separadores |
| accent (disco de acreción) | #F2A33A | Play, elemento activo, canción actual |
| accent-hover | #FFB95A | Hover del acento |
| ember | #D9531E | Degradados, detalles secundarios |
| photon | #FFE7BF | Barra de progreso, brillo del "núcleo" |
| text | #F5EBDD | Texto principal |
| text-muted | #A99B8C | Texto secundario |
| text-disabled | #6B5F54 | Deshabilitado |
| error | #E5484D | Errores |
- Los fondos de carátula requieren un contraste mínimo de 4,5:1 con el texto principal y el secundario del tema vigente.
- Degradado superior del panel central: de #3D2410 (≈35% de opacidad) a transparente en los primeros ~300 dp.
- La interfaz usa temas oscuros. Los colores se exponen mediante la extensión de tema `AstraColors`.
- Tipografía: Inter incluida como asset (sin descargas en ejecución), con fuente de respaldo CJK (hay títulos en japonés).

## Estructura responsive
- Ancho ≥ 840 dp: shell de escritorio. Menor: shell móvil. (Aplica también a tablets y ventanas redimensionadas.)

## Escritorio
- Barra lateral izquierda: "Tu biblioteca" con las playlists del usuario (portada o mosaico, nombre, nº de canciones), botón Crear, plegable a solo iconos (72 dp; expandida ~300 dp).
- Centro (panel redondeado 8 dp, márgenes de 8 dp): campo de búsqueda arriba; rejilla de accesos rápidos (últimas playlists escuchadas, 2 filas × hasta 4, tile de 64 dp con portada y título); debajo, tabla de canciones recientes (#, título con portada, álbum, duración; fila de 56 dp; hover; canción actual en acento con indicador).
- Barra inferior (88 dp, ancho completo): izquierda portada 56 dp + título + artista; centro aleatorio, anterior, play (círculo), siguiente, repetir, y debajo barra de progreso con tiempos; derecha SOLO volumen (icono mute + slider). Sin cola, letras, pantalla completa ni otros botones.
- Al hacer clic en la portada o el título de la barra inferior se abre el reproductor ampliado con acceso a la cola.

## Celular
- Inicio: accesos rápidos (2 columnas × hasta 4 filas, últimas playlists) y debajo lista de canciones recientes.
- Menú inferior de 3 elementos: Inicio, Buscar (busca en la lista de canciones), Biblioteca. Sin Premium ni Crear.
- Biblioteca: playlists del usuario con botón "+" (Crear playlist) en la cabecera, favoritos y acceso a Ajustes (carpetas de música, escanear).
- Mini-reproductor flotante sobre el menú (portada, título, artista, play); al tocarlo abre el reproductor a pantalla completa (portada grande, progreso, controles, cola).

## Ajustes → Apariencia

En móvil, abre **Biblioteca → Ajustes → Apariencia**. En escritorio, entra
por **Ajustes** en la barra lateral o por el engranaje si está plegada. Ambas
vistas abren el mismo diálogo desplazable.

| Tema predefinido | Paleta |
| --- | --- |
| **Gargantua** (predeterminado) | Fondo casi negro y acento ámbar |
| **Órbita** | Fondo azul oscuro y acento celeste |
| **Nebulosa** | Fondo violeta oscuro y acento lavanda |
| **Aurora** | Fondo verde oscuro y acento menta |

Al seleccionar un tema, la **Vista previa** muestra una muestra de sus colores
y los aplica temporalmente a toda la interfaz. **Aplicar** guarda la selección.
**Cancelar** cierra la vista previa y recupera el tema activo.

En **Mis temas**, **Crear tema** abre el editor a partir de la paleta activa.
También puedes abrir un tema existente y elegir **Editar**. Usa el selector de
color o el campo hexadecimal para ajustar la paleta en vivo. El editor avisa
si encuentra combinaciones de bajo contraste. **Guardar como nuevo tema** pide
un nombre y guarda una copia, incluso si partiste de un tema predefinido.
**Guardar cambios** actualiza un tema personalizado. Al cancelar una edición
abierta desde una vista previa, vuelves a la vista previa del tema original.
Si abriste el editor desde **Crear tema**, cancelar recupera el tema activo.

El menú de cada tema personalizado permite renombrarlo o eliminarlo. Si
eliminas el tema activo, vuelve Gargantua. La paleta guardada en el formato
anterior se recupera como **Mi paleta**.

## Componentes y comportamiento
- Portada de playlist: mosaico 2×2 de las primeras 4 portadas distintas; si no hay, degradado con nota musical en acento.
- Play, canción actual y elementos activos en acento; aleatorio y repetir activos en acento con punto indicador.
- Barra de progreso: photon (blanco cálido), acento al pasar el ratón.
- Animaciones suaves (150-200 ms), sin efectos pesados. Áreas táctiles ≥ 48 dp, foco visible con teclado en escritorio, tooltips.
