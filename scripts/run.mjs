// Atalhos npm -> Flutter. Acha o Flutter, o Java e o Android SDK sozinho,
// mesmo que o terminal ainda não conheça o PATH novo.
import { spawnSync } from 'node:child_process';
import { existsSync, copyFileSync, mkdirSync } from 'node:fs';
import { delimiter, join } from 'node:path';

const task = process.argv[2];
const extra = process.argv.slice(3);

const flutterDirs = [process.env.FLUTTER_HOME, 'C:\\src\\flutter'].filter(Boolean);
const flutterHome = flutterDirs.find((d) => existsSync(join(d, 'bin')));
const jdkRoot = 'C:\\Program Files\\Microsoft';
let javaHome = process.env.JAVA_HOME;
if (!javaHome || !existsSync(javaHome)) {
  try {
    const { readdirSync } = await import('node:fs');
    const d = readdirSync(jdkRoot).find((n) => n.startsWith('jdk-17'));
    if (d) javaHome = join(jdkRoot, d);
  } catch {}
}
const androidHome = process.env.ANDROID_HOME || 'C:\\src\\android-sdk';

const env = { ...process.env };
// No Windows a variável chama "Path": mexer em "PATH" cria uma cópia e quebra tudo.
const pathKey = Object.keys(env).find((k) => k.toLowerCase() === 'path') ?? 'PATH';
if (flutterHome) env[pathKey] = [join(flutterHome, 'bin'), env[pathKey]].join(delimiter);
if (javaHome) env.JAVA_HOME = javaHome;
if (existsSync(androidHome)) {
  env.ANDROID_HOME = androidHome;
  env.ANDROID_SDK_ROOT = androidHome;
}
env.PUB_ENVIRONMENT = 'interfone_moto';

function flutter(args) {
  const r = spawnSync('flutter', args, { stdio: 'inherit', env, shell: true });
  if (r.status !== 0) process.exit(r.status ?? 1);
}

switch (task) {
  case 'dev:edge':
    // Abre o app no Edge, em janela do tamanho de um celular.
    flutter([
      'run', '-d', 'edge', '--web-port', '5173',
      '--web-browser-flag', '--window-size=430,900',
      ...extra,
    ]);
    break;
  case 'build:apk': {
    // Só arm64 (todo celular moderno): o APK fica ~3x menor.
    flutter(['build', 'apk', '--release', '--target-platform', 'android-arm64', ...extra]);
    mkdirSync('dist', { recursive: true });
    const src = 'build/app/outputs/flutter-apk/app-release.apk';
    if (existsSync(src)) {
      copyFileSync(src, 'dist/interfone-moto.apk');
      console.log('\nAPK pronto: dist/interfone-moto.apk');
    }
    break;
  }
  case 'install:android': {
    const adb = join(androidHome, 'platform-tools', 'adb.exe');
    const r = spawnSync(adb, ['install', '-r', 'dist/interfone-moto.apk'], { stdio: 'inherit', env });
    process.exit(r.status ?? 1);
    break;
  }
  case 'licenses':
    flutter(['doctor', '--android-licenses']);
    break;
  case 'doctor':
    flutter(['doctor', '-v']);
    break;
  case 'analyze':
    flutter(['analyze']);
    break;
  case 'get':
    flutter(['pub', 'get']);
    break;
  default:
    console.log('Uso: node scripts/run.mjs <dev:edge|build:apk|install:android|licenses|doctor|analyze|get>');
    process.exit(1);
}
