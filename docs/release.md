# Instalación y empaquetado de AstraMusic

La [v1.3.0](https://github.com/nicorioso/AstraMusic/releases/tag/v1.3.0) se
publicó para Android y Linux x86-64 desde el tag `v1.3.0`. En
[`pubspec.yaml`](../pubspec.yaml) corresponde a `1.3.0+5`.

Desde la raíz del proyecto y en el commit que se va a publicar, usa Flutter
3.47.x y Dart 3.13.x con los requisitos del [README](../README.md):

```bash
version=v1.3.0
flutter clean
flutter pub get
flutter analyze --no-pub
flutter test --reporter failures-only
mkdir -p dist
```

## Firma de Android

Para una primera publicación, genera una clave privada. Para una actualización,
usa la misma clave del APK publicado anteriormente. `keytool` solicitará las contraseñas
de forma interactiva; guarda el archivo y sus credenciales en un lugar seguro.

```bash
keytool -genkeypair -v -keystore /ruta/privada/astramusic-release.jks \
  -storetype PKCS12 -keyalg RSA -keysize 3072 -validity 10000 \
  -alias astramusic
```

Crea `android/key.properties` con estos cuatro valores reales:

```properties
storeFile=/ruta/privada/astramusic-release.jks
storePassword=CLAVE_DEL_ALMACEN
keyAlias=astramusic
keyPassword=CLAVE_DE_LA_LLAVE
```

Escribe las contraseñas sin comillas: en un archivo `.properties`, las comillas
se interpretan como parte del valor y la firma falla aunque la clave sea correcta.
`storeFile` puede ser absoluto o relativo a `android/` o `android/app/`.
Gradle exige una firma para `release`.
Si Gradle informa `keystore password was incorrect`, comprueba que
`storePassword` corresponda al almacén indicado por `storeFile`; `keyPassword`
corresponde a la llave de `keyAlias`. No publiques ni registres esas claves.
Conserva el almacén y sus claves fuera del repositorio; ambos archivos están
excluidos por Git. No uses la clave de depuración para publicar.
La versión publicada se define en `pubspec.yaml` (`versionName+versionCode`)
y el identificador Android es `com.nicorioso.astramusic`.

Desde v1.2.0, el APK integra `youtubedl-android` y FFmpeg para descargas de
YouTube y declara el permiso `INTERNET`. `android/app/build.gradle.kts` usa
`jniLibs.useLegacyPackaging` y el tipo `release` referencia
`android/app/proguard-rules.pro` para conservar clases del motor. La
minificación no está activada explícitamente. Comprueba las descargas en el
APK firmado antes de distribuirlo; el botón **Actualizar motor** requiere red
y solo se ejecuta a petición del usuario.

### Generar y comprobar el APK

Con las herramientas `apksigner`, `aapt2` y `adb` del SDK en el `PATH`:

```bash
flutter build apk --release
cp build/app/outputs/flutter-apk/app-release.apk "dist/AstraMusic-${version}.apk"
apksigner verify --verbose --print-certs "dist/AstraMusic-${version}.apk"
aapt2 dump badging "dist/AstraMusic-${version}.apk" | grep '^package:'
```

Para v1.3.0, verifica el paquete `com.nicorioso.astramusic`, `versionName`
`1.3.0` y `versionCode` `5`. Compara el SHA-256 del certificado firmante
con el del APK anterior mediante `apksigner verify --print-certs`.

### Probar instalación y actualización en Android

- En un dispositivo de prueba, instala el APK firmado con
  `adb install "dist/AstraMusic-${version}.apk"`. Comprueba arranque,
  reproducción local, controles en segundo plano y una descarga de YouTube.
- En otro dispositivo o perfil de prueba, instala la versión oficial anterior.
  Crea una playlist, agrega favoritos y deja una cola con posición guardada.
  Actualiza sobre esa instalación y vuelve a abrir AstraMusic:

  ```bash
  adb install -r "dist/AstraMusic-${version}.apk"
  ```

  Comprueba que se conservan biblioteca, playlists, favoritos y sesión. Prueba
  también la fila manual y la persistencia de un tema tras reiniciar la app.
  Si aparece `INSTALL_FAILED_UPDATE_INCOMPATIBLE`, revisa el certificado. La
  prueba de actualización requiere mantener la instalación y sus datos.

## Paquete Linux x86-64

Desde un entorno de compilación Linux x86-64, genera el bundle completo e
incluye [`linux/install.sh`](../linux/install.sh) junto al ejecutable:

```bash
flutter build linux --release
bundle=build/linux/x64/release/bundle
install -m 755 linux/install.sh "$bundle/install.sh"
tar -czf "dist/AstraMusic-${version}-linux-x64.tar.gz" -C "$bundle" .
tar -tzf "dist/AstraMusic-${version}-linux-x64.tar.gz"
```

Comprueba que el listado incluye `astramusic`, `install.sh`, `lib/`, `data/`
y los avisos de licencia. Extrae el paquete en una carpeta vacía para probarlo:

```bash
paquete=$(mktemp -d)
tar -xzf "dist/AstraMusic-${version}-linux-x64.tar.gz" -C "$paquete"
test -x "$paquete/astramusic" && test -x "$paquete/install.sh"
(cd "$paquete" && ./install.sh)
```

Usa una cuenta de prueba. El script copia el bundle a
`${XDG_DATA_HOME:-$HOME/.local/share}/astramusic-install/bundle` y registra
`com.nicorioso.astramusic.desktop` en el directorio `applications` del usuario.
Abre AstraMusic desde el menú y comprueba el icono, la reproducción y la cola.

Para probar la actualización, instala primero el paquete anterior con su
`install.sh` en esa misma cuenta. Crea una biblioteca de prueba con playlists,
favoritos y una sesión guardada. Cierra AstraMusic, ejecuta el `install.sh` del
nuevo paquete y verifica que el mismo acceso abre el bundle nuevo y conserva
los datos. Comprueba también **Añadir a fila** y **Ajustes → Apariencia**.

## Publicación

Calcula los hashes finales después de las pruebas:

```bash
(cd dist && sha256sum "AstraMusic-${version}.apk" "AstraMusic-${version}-linux-x64.tar.gz")
```

Adjunta ambos archivos al release del tag correspondiente en GitHub. Incluye
los SHA-256 en las notas junto con la instrucción `./install.sh` para Linux y
el estado de Windows. Tras publicar, descarga ambos adjuntos desde sus enlaces
públicos, compara sus hashes con los de las notas y actualiza las descargas
directas del README.

## Referencia de compilación en Windows

La distribución de v1.3.0 para Windows está aplazada. El proyecto conserva el
runner y las herramientas de compilación. En Windows, con Visual Studio y la
carga de trabajo de C++ de escritorio, puedes generar el bundle con
`flutter build windows --release`. Queda en
`build/windows/x64/runner/Release/`.

Para empaquetar con Inno Setup 6.3 o posterior, ejecuta desde la raíz:

```powershell
.\windows\build-installer.ps1
```

El [script](../windows/build-installer.ps1) analiza, prueba y compila antes
de invocar Inno Setup. Usa `-Iscc` para indicar la ruta a `ISCC.exe` si no está
en el `PATH`. Si el bundle ya existe, puedes ejecutar
`ISCC.exe windows/installer.iss` directamente. El
[script de Inno Setup](../windows/installer.iss) y el de PowerShell todavía
usan 1.2.0 para el nombre del instalador
(`build/windows/installer/AstraMusic-Setup-1.2.0.exe`).

## Licencias en los paquetes

`LICENSE` (MIT) y `assets/fonts/OFL.txt` (SIL OFL 1.1 de Inter) se incluyen
como recursos de Flutter en Android y Linux. El bundle de Linux también coloca
`LICENSE` en la raíz y `licenses/Inter-OFL.txt` junto al ejecutable. Distribuye
el bundle completo y conserva ambos avisos al crear otro formato de paquete.
