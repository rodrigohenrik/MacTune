# MacTune

[English](README.md) | [Português (BR)](README.pt-BR.md) | **Español**

Aplicación nativa para macOS que monitorea, diagnostica y mantiene tu Mac, con una interfaz oscura. Escrita en SwiftUI, sin dependencias externas, pensada para uso personal.

MacTune muestra qué ocurre con la CPU, la memoria, la red y el disco, limpia lo que macOS reconstruye por sí solo, desinstala apps sin dejar restos, gestiona los elementos de inicio y avisa cuando algo sale de lo normal. Toda acción que borra archivos tiene una simulación previa, y nada se elimina de forma definitiva sin confirmación.

## Capturas de pantalla

La interfaz de la app (aquí en inglés; también existe en portugués y español). Los datos de red están difuminados.

![Resumen](docs/overview.png)

![Rendimiento](docs/performance.png)

![Red](docs/network.png)

![Disco](docs/disk.png)

![Limpieza](docs/cleaning.png)

## Funciones

**Monitor**

- **Resumen:** indicadores de CPU, memoria y disco, estado del sistema, gráficos en vivo y ficha del Mac (modelo, procesador, memoria, gráficos, resolución, SSD).
- **Rendimiento:** historial de CPU, memoria y swap (en vivo, 1 hora, 24 horas, 7 días) y carga por núcleo.
- **Red:** velocidad en tiempo real, latencia, IP local y pública, Wi-Fi y prueba de velocidad (Apple u Ookla).
- **Disco:** espacio libre, lectura y escritura en vivo y mapa de uso por categoría.
- **Barra de menús:** porcentaje de memoria en el ícono y un popup con reloj, CPU, memoria, swap, disco, red y accesos directos.

**Herramientas**

- **Optimizar:** botón en el Resumen que ejecuta las funciones marcadas con animación por etapas y muestra una tabla de antes y después (swap, RAM, procesos, disco). Guarda un informe en texto.
- **Limpieza:** cachés de apps, registros, `~/.cache`, Papelera, npm, Xcode DerivedData, Homebrew, Docker/Colima, purga de memoria, DNS y reducción de animaciones. Incluye modo Simular.
- **Procesos:** memoria agrupada por aplicación (todos los procesos auxiliares de una app sumados) y opción de cerrar la app completa.
- **Inicio:** elementos de inicio de sesión, agentes de usuario, agentes del sistema y elementos registrados por apps, cada uno con interruptor.
- **Desinstalar:** mueve la app y los restos de la Biblioteca a la Papelera, con selección archivo por archivo.
- **Archivos grandes:** busca en Descargas, Escritorio, Documentos y Películas y los muestra en el Finder. No borra nada.
- **Alertas:** notificaciones por swap alto, poco espacio en disco, CPU alta sostenida (3 minutos) y presión de memoria crítica.

## Requisitos

- macOS 13 o posterior.
- Para compilar: Xcode Command Line Tools (`xcode-select --install`). No se necesita Xcode completo.
- `build.sh` genera una app universal (Apple Silicon e Intel) por defecto. Para una sola arquitectura, ejecuta `ARCHS=arm64 ./build.sh` o `ARCHS=x86_64 ./build.sh`.

## Instalación

1. Descarga `MacTune.dmg` desde la [última release](https://github.com/rodrigohenrik/MacTune/releases/latest), o genera el instalador (ver Compilar) y abre `dist/MacTune.dmg`.
2. Arrastra MacTune a la carpeta Aplicaciones, como indica la ventana del instalador.
3. En el primer arranque, macOS bloquea la app, porque la firma es local (ad-hoc), sin certificado de Apple. Es lo esperado. Haz clic en **OK** (no en Mover a la papelera) y luego:
   - **macOS 15 o posterior:** abre Ajustes del Sistema, Privacidad y seguridad, baja hasta Seguridad, haz clic en **Abrir de todos modos** junto al mensaje de MacTune y confirma con Touch ID o tu contraseña. Clic derecho, Abrir ya no funciona en macOS 15.
   - **macOS 14 o anterior:** haz clic derecho en la app, elige Abrir y confirma.
   - **Alternativa por Terminal:** `xattr -dr com.apple.quarantine /Applications/MacTune.app`

   Esta aprobación se pide una sola vez.

## Compilar

```bash
git clone https://github.com/rodrigohenrik/MacTune.git
cd MacTune
chmod +x build.sh
./build.sh
```

El script compila con `swiftc`, arma el `.app`, genera el ícono, firma localmente y crea el DMG con ventana de instalación. La salida queda en `dist/`.

Para verificar solo los tipos, sin generar la app:

```bash
swiftc -swift-version 5 -parse-as-library -target x86_64-apple-macos13.0 -typecheck Sources/*.swift
```

El fondo del instalador (`Tools/background.png` y `Tools/background@2x.png`) lo genera `Tools/make_bg.py`, que usa Pillow. La compilación usa los PNG ya versionados cuando Pillow no está instalado.

## Permisos

macOS pide cada uno la primera vez que se usa la función:

- **Automatización (System Events):** leer y cambiar los elementos de inicio de sesión en la pantalla Inicio.
- **Automatización (Finder):** vaciar la Papelera.
- **Notificaciones:** alertas.
- **Administrador:** solo para la purga de memoria y la limpieza de DNS. La app usa el diálogo estándar de macOS y nunca ve la contraseña.
- **Acceso a carpetas (Documentos, Descargas, Escritorio):** análisis de disco y Archivos grandes.
- **Ubicación:** solo para leer el nombre de la red Wi-Fi, que macOS vincula a este permiso. Tu ubicación nunca se lee ni se guarda. Si la niegas, la pantalla Red muestra la conexión sin el nombre.

## Seguridad: qué borra la app

- Solo elimina cachés que el sistema o la app recrean solos, con más de N días (7 por defecto, configurable).
- Omite las cachés de apps abiertas y una lista de carpetas protegidas (modelos de IA, Playwright, Colima, Homebrew y otras). Puedes añadir carpetas a la lista en la pantalla Limpieza.
- Nunca toca `com.apple.*`, documentos, proyectos ni volúmenes de Docker.
- Desinstalar mueve a la Papelera, nunca borra directamente. Las apps de Apple y del sistema están protegidas.
- Inicio usa `launchctl enable/disable`. Ningún archivo se mueve ni se elimina.
- Vaciar la Papelera es permanente y viene desactivado por defecto.
- Funciones activadas por defecto: cachés de apps, registros, `~/.cache`, npm, Xcode DerivedData y Homebrew.

## Prueba de velocidad

Dos motores, elegidos en la pantalla Red:

- **Apple:** usa la herramienta nativa `networkQuality` de macOS. No hay que instalar nada.
- **Ookla:** usa el Speedtest CLI oficial, si está instalado. La app no incluye el binario. Instalación:

  ```bash
  brew tap teamookla/speedtest
  brew trust --formula teamookla/speedtest/speedtest
  brew install speedtest
  ```

  Los términos de Ookla limitan el CLI al uso personal y no comercial, y redistribuirlo exige una licencia propia. Revisa los términos oficiales antes de usarlo de otra forma.

## Impacto real de la optimización

Medido en un iMac de 2017 con 8 GB de RAM, comparando el estado antes y después de una ejecución:

| Métrica | Limpieza sin purga | Limpieza con purga |
|---|---|---|
| Espacio liberado | 194 MB | 176 MB |
| RAM en uso | sin cambio | 0,54 GB menos |
| Swap | sin cambio | sin cambio |
| Presión de memoria | normal | normal |

Limpiar cachés libera disco, pero no hace el Mac más rápido. macOS recrea las cachés y, justo después de borrarlas, Spotlight puede reindexar durante unos minutos. La purga devuelve memoria solo de forma temporal, porque descarta la caché de archivos que el sistema vuelve a armar. La mejora duradera viene de cerrar apps pesadas, desactivar elementos de inicio que no usas y, en último caso, más RAM. MacTune sirve para ver esto con números, no para prometer milagros.

## Línea de comandos

Mide, ejecuta la limpieza segura (sin purga, DNS, Papelera ni animaciones, que piden contraseña o son permanentes) y mide de nuevo, sin abrir la ventana:

```bash
dist/MacTune.app/Contents/MacOS/MacTune --optimize-report ~/ruta/de/la/carpeta
```

Genera `otimizacao-headless.txt` y `.json` en la carpeta indicada.

Dos diagnósticos más: `MacTune --check-update` (comprobación de actualizaciones) y `MacTune --test-notification` (muestra el estado del permiso de notificaciones y envía una notificación de prueba).

## Dónde se guardan los datos

- Historial de 7 días: `~/Library/Application Support/MacTune/history.json`
- Informes de optimización: `~/Library/Application Support/MacTune/reports/`
- Preferencias: `defaults read com.rodrigohenrik.mactune`

No se envía nada a internet, salvo tres consultas: la IP pública (`api.ipify.org`, solo cuando haces clic), la prueba de velocidad que inicias tú y la comprobación de actualizaciones (abajo). Ningún dato tuyo ni de tu Mac se sube.

## Actualizaciones

MacTune consulta la página de Releases de GitHub de este repositorio una vez al día (`api.github.com`, anónimo, no se envía nada sobre ti). Cuando hay una versión más nueva, aparece una tarjeta de actualización en la barra lateral y en el popup de la barra de menús, y recibes una notificación del sistema por versión. Nunca descarga ni instala nada por sí solo: la tarjeta abre la página de la release. Desactívalo o comprueba al instante en Limpieza, Ajustes. Desde la terminal: `MacTune --check-update`.

Las versiones siguen [Semantic Versioning](https://semver.org/). Los cambios están en [CHANGELOG.md](CHANGELOG.md). Quien mantiene publica con `Tools/release.sh X.Y.Z`.

## Estructura

```
Info.plist              Metadatos de la app (versión 1.0, bundle id)
build.sh                Compila, firma y crea el DMG
Tools/                  Generadores del ícono y del fondo del instalador, verificador de textos, script de release
CHANGELOG.md           Historial de versiones
Resources/              Traducciones (en.lproj, pt-BR.lproj)
docs/                   Capturas de pantalla usadas en este README
Sources/
  MacTuneApp.swift      Punto de entrada, ventana, barra de menús, modo headless
  Monitor.swift         Muestreo (CPU, red, disco) e historial
  Stats.swift           Memoria, swap, disco y presión de memoria
  SystemInfo.swift      Ficha del Mac, red, Wi-Fi, prueba de velocidad
  Engine.swift          Funciones de limpieza y agrupación de procesos
  Model.swift           Estado de la pantalla Limpieza
  Optimizer.swift       Medición antes y después e informe
  OptimizeView.swift    Pantalla animada de optimización
  Alerts.swift          Notificaciones
  I18n.swift            Localización y selector de idioma
  LocationAccess.swift  Permiso de Ubicación (necesario para el nombre del Wi-Fi)
  Startup.swift         Elementos de inicio
  Uninstaller.swift     Desinstalador
  ViewsCore.swift       Tema, componentes, gráficos
  ViewsMain.swift       Resumen, Rendimiento, Red, Disco
  Views.swift           Limpieza, Procesos, Archivos grandes, Desinstalar, popup
```

## Limitaciones conocidas

- Firma local: Gatekeeper pide aprobación manual en el primer arranque. Distribuir sin el aviso exige una cuenta Apple Developer para firmar y notarizar.
- No se leen la temperatura ni los ventiladores, porque requieren un componente con privilegios de administrador.
- La app es una compilación universal (Apple Silicon e Intel). Se desarrolló en un Mac Intel con macOS 15, así que la versión para Apple Silicon tuvo menos pruebas. Informa cualquier problema.
- La interfaz está disponible en inglés, portugués (BR) y español. El idioma se cambia en Limpieza, Ajustes.

## Ideas para el futuro

- Limpieza programada con resumen semanal.
- Búsqueda de instaladores olvidados y archivos duplicados.
- Firma y notarización.

## Licencia

[PolyForm Noncommercial 1.0.0](LICENSE.md). El código está abierto para lectura, estudio y uso personal o no comercial. No se permite el uso comercial por parte de terceros. Copyright (c) 2026 Rodrigo Henrik, ver el archivo [NOTICE](NOTICE).
