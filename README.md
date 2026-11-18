# 🐾 PawID — Aplicación móvil

Identificación digital de mascotas mediante código QR, historial médico, calendario de cuidados con recordatorios locales y mapa de veterinarias cercanas.

Proyecto de Título · Ingeniería en Informática · INACAP · Grupo G04 · 2026

---

## 1. Funcionalidades

| Módulo | Descripción |
|---|---|
| Cuentas | Registro con correo y contraseña o con Google (OAuth 2.0), ambos con Supabase Auth. Un correo corresponde a una sola cuenta. Recuperación de contraseña con un código enviado al correo |
| Mascotas | Ficha con foto, especie, raza, peso, vacunas y descripción |
| Código QR | Cada mascota tiene un QR con su identificador aleatorio (UUID). Al escanearlo se abre la **Vista Pública de Emergencia** con los datos de contacto del dueño, sin exponer otros datos personales |
| Historial médico | Registro de consultas, vacunas y tratamientos; exportación a PDF |
| Calendario | Eventos de cuidado (vacunas, controles, medicamentos) |
| Recordatorios | Notificaciones **locales** programadas en el teléfono (1 día antes, 1 hora antes o a la hora del evento). Funcionan sin internet y con la app cerrada |
| Veterinarias | Mapa con veterinarias cercanas (OpenStreetMap + Overpass API) |

## 2. Tecnologías

| Capa | Tecnología |
|---|---|
| App móvil | Flutter (Dart) para Android e iOS |
| Backend | Supabase: PostgreSQL, Storage, PostgREST y funciones SQL |
| Autenticación | Supabase Auth (correo y contraseña + Google Sign-In). Contraseñas protegidas con bcrypt |
| Control de acceso | Row Level Security (RLS): cada usuario solo accede a sus propios datos |
| Mapas | OpenStreetMap (`flutter_map`) y Overpass API |
| Notificaciones | `flutter_local_notifications` + `timezone` (zona America/Santiago) |
| Vista Pública de Emergencia | Página HTML estática en Vercel: https://pawid-qr.vercel.app (código en [PawID_Escanear](https://github.com/MrLukitas17/PawID_Escanear)) |
| CI/CD | GitHub Actions (análisis, pruebas, APK y keep-alive de Supabase) |

## 3. Requisitos previos

| Herramienta | Versión |
|---|---|
| Flutter SDK (canal stable) | 3.44.4 (versión usada por el equipo y el CI) |
| Dart SDK | 3.12.2 (incluido en Flutter) |
| Java JDK | 17 |
| Android Studio + Android SDK | Última versión estable |
| Xcode + CocoaPods (solo iOS) | iOS 13.0 como mínimo |

Comprueba el entorno con:

```bash
flutter doctor
```

## 4. Estructura del proyecto

```
lib/
├── main.dart              Punto de entrada (Supabase + notificaciones)
├── models/                Pet, Evento, RegistroMedico, Veterinaria
├── services/              Autenticación, Supabase, QR, PDF, calendario,
│                          notificaciones y veterinarias
├── screens/               Pantallas de la app
├── widgets/               Componentes reutilizables
└── theme/                 Colores y estilos
supabase/migrations/       Scripts SQL del backend
test/                      Pruebas automatizadas
.github/workflows/         CI y keep-alive de Supabase
env.example.json           Plantilla de variables de entorno
```

## 5. Configuración (variables de entorno)

Las claves **no se guardan en el código**. Se entregan al compilar desde un archivo `env.json` que está en `.gitignore`.

1. Copia la plantilla:
   ```bash
   cp env.example.json env.json
   ```
2. Completa los valores:

| Variable | Dónde se obtiene |
|---|---|
| `SUPABASE_URL` | Supabase → Project Settings → API → Project URL |
| `SUPABASE_ANON_KEY` | Supabase → Project Settings → API → clave `anon` (pública) |
| `GOOGLE_WEB_CLIENT_ID` | Google Cloud Console → Credenciales → cliente OAuth "Aplicación web" |
| `PUBLIC_SITE_URL` | Dirección de la Vista Pública de Emergencia, sin "/" al final: `https://pawid-qr.vercel.app` |

## 6. Backend (Supabase)

- **Tablas:** `usuarios` (perfil, ligado a Supabase Auth con `auth_id`), `mascotas`, `historial_medico`, `calendario` y `veterinarias` (caché de OpenStreetMap).
- **Storage:** bucket `mascotas-fotos`. Lectura pública; cada usuario solo sube archivos en su propia carpeta.

### 6.1 Scripts SQL

Ejecuta en *SQL Editor*, en este orden:

| Script | Qué hace |
|---|---|
| `supabase/migrations/20261117_ficha_publica.sql` | Función `ficha_publica(uuid)`: entrega solo los datos públicos de la mascota a quien escanea el QR (sin correo ni historial médico) |
| `supabase/migrations/20261118_1_auth.sql` | Parte 1: liga `usuarios` con Supabase Auth (`auth_id`) y crea `vincular_usuario`, `mi_usuario_id` y `correo_registrado`. No cambia permisos |
| `supabase/migrations/20261118_2_rls.sql` | Parte 2: activa RLS en las tablas de la app y en el bucket de fotos. Ejecutar cuando el sitio web ya use Supabase Auth |

### 6.2 Configuración de Supabase Auth

Los flujos siguen los diagramas BPMN de *Inicio de Sesión*, *Crear Cuenta* y *Cambiar Contraseña*.

| Dónde | Qué configurar |
|---|---|
| *Authentication → Sign In / Providers → Email* | **Enable Email provider** activado, **Confirm email** desactivado (la cuenta queda creada al registrarse) y largo mínimo de contraseña **10** |
| *Authentication → Sign In / Providers → Google* | Activar Google con el `GOOGLE_WEB_CLIENT_ID` |
| *Authentication → Emails → SMTP Settings* | Servidor de correo propio (ej. Gmail: `smtp.gmail.com`, puerto `465`, con contraseña de aplicación). El servidor incluido en Supabase solo envía a los miembros del equipo y como máximo 2 correos por hora |
| *Authentication → Emails → Templates → Reset Password* | Plantilla con el código de recuperación (abajo) |

**Plantilla "Reset Password"** (asunto: `Tu código de recuperación de PawID`):

```html
<h2>Recupera tu contraseña de PawID</h2>
<p>Ingresa este código en la app para crear tu nueva contraseña:</p>
<p style="font-size:28px;font-weight:bold;letter-spacing:6px">{{ .Token }}</p>
<p>El código vence en 1 hora. Si no solicitaste el cambio, ignora este correo.</p>
```

**Recuperación de contraseña en la app:**
1. El usuario ingresa su correo; si no está registrado, se muestra "Correo no encontrado".
2. Supabase envía el código de recuperación al correo.
3. El usuario ingresa el código; Supabase lo valida.
4. El usuario ingresa la nueva contraseña (mismos requisitos del registro) y Supabase la actualiza.

## 7. Ejecutar y compilar

```bash
git clone <URL-del-repositorio>
cd <carpeta-del-repositorio>
flutter pub get
```

**Ejecutar en modo desarrollo** (emulador o teléfono conectado):

```bash
flutter run --dart-define-from-file=env.json
```

**Generar el APK de Android:**

```bash
flutter build apk --release --dart-define-from-file=env.json
```

El archivo queda en `build/app/outputs/flutter-apk/app-release.apk`.

**iOS** (requiere Mac):

```bash
cd ios && pod install && cd ..
flutter build ipa --dart-define-from-file=env.json
```

Antes de compilar, abre `ios/Runner.xcworkspace` en Xcode y elige el equipo de firma en *Signing & Capabilities*.

**Pruebas:**

```bash
flutter test
```

## 8. Integración continua (GitHub Actions)

| Workflow | Cuándo corre | Qué hace |
|---|---|---|
| `ci.yml` | Cada *push* a `main` o `feature/**` y cada *pull request* | `flutter analyze`, `flutter test` y compila el APK (se descarga desde la pestaña *Actions*) |
| `keep-alive.yml` | Cada 3 días | Hace una consulta liviana para que el plan gratuito de Supabase no se pause |

Ambos usan los secretos `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `GOOGLE_WEB_CLIENT_ID` y `PUBLIC_SITE_URL`. Se configuran en *Settings → Secrets and variables → Actions*.

## 9. Flujo de ramas

- `main`: versión estable, la que se entrega.
- `feature/<funcionalidad>`: una rama por historia de usuario o módulo. Se integra a `main` mediante *pull request* cuando el CI pasa.

## 10. Problemas frecuentes

| Problema | Solución |
|---|---|
| `Faltan SUPABASE_URL o SUPABASE_ANON_KEY` | Compilaste sin `--dart-define-from-file=env.json` o el archivo está vacío |
| `flutter.sdk not set in local.properties` | Ejecuta `flutter pub get` o abre el proyecto una vez en Android Studio |
| Error de versión de Java | Configura JDK 17 en Android Studio (*Settings → Build Tools → Gradle → Gradle JDK*) |
| Falla el inicio con Google | Revisa que la huella SHA-1 esté registrada en Google Cloud Console y que el Client ID web coincida con el de Supabase |
| No llegan los recordatorios | Revisa el permiso de notificaciones y que el ahorro de batería no bloquee PawID |
| El QR muestra "Ficha no encontrada" | Ejecuta el script `ficha_publica` en Supabase y revisa que la mascota esté guardada en la nube |
| No llega el código de recuperación | Revisa la carpeta de spam y que el SMTP propio esté configurado (sección 6.2) |
| "El código no es válido o ya venció" | El código dura 1 hora y sirve una sola vez. Usa "Reenviar código" |
| Una pantalla aparece vacía después de iniciar sesión | Revisa que los scripts `20261118_1_auth.sql` y `20261118_2_rls.sql` se hayan ejecutado completos |
