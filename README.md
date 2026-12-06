# Interfone Moto

Interfone para fones Bluetooth de capacete (tipo Y10), **sem internet**.
Cada celular fica pareado ao seu fone; os dois celulares conversam direto pelo
Wi-Fi do hotspot do Android (WebRTC, sem servidor).

```
[Fone A] ⇄ BT ⇄ [Android = hotspot] ⇄ Wi-Fi local ⇄ [iPhone] ⇄ BT ⇄ [Fone B]
```

## Testar no PC (navegador)

```
npm run dev:edge
```

Abre no Edge. No navegador dá para:

- **Testar meu fone**: você fala e se ouve de volta pelo mesmo caminho do áudio real (use fone de ouvido, senão dá microfonia).
- **Entrar pelo IP**: conectar numa sala criada no Android (a sala só pode ser criada no app do celular).

## Gerar o APK (Android)

Se o build reclamar de licenças do Android SDK: `npm run licenses` e responda `y`.

```
npm run build:apk          # gera dist/interfone-moto.apk
npm run install:android    # instala por USB (depuração USB ligada)
```

Ou mande `dist/interfone-moto.apk` pelo WhatsApp (se o WhatsApp bloquear, mande dentro de um .zip ou pelo Drive).

## iPhone (grátis)

O iPhone só compila em Mac. Usamos o Mac gratuito do GitHub:

1. Suba este projeto num repositório **público** do GitHub.
2. Aba **Actions → Build → Run workflow**. Ao fim, baixe o artefato `interfone-moto-ipa`.
3. No PC, abra o **Sideloadly**, ligue o iPhone por USB, arraste o `.ipa` e entre com o Apple ID dela.
4. No iPhone: Ajustes → Geral → VPN e Gerenciamento de Dispositivo → confiar no seu Apple ID.

Com Apple ID gratuito o app **expira em 7 dias**: repita o passo 3.

## Como usar

1. Android: ligue o roteador Wi-Fi (hotspot). Não precisa de internet nem de chip.
2. iPhone: conecte nesse Wi-Fi.
3. Pareie cada fone Bluetooth no seu próprio celular.
4. Android: **Criar sala**. iPhone: **Entrar na sala** e leia o QR.

## Estrutura

- `lib/core/intercom_engine.dart`: conexão (WebSocket local) + áudio (WebRTC) + reconexão.
- `lib/core/signaling_server*.dart`: servidor local (só celular; no navegador não existe).
- `lib/core/background_service.dart`: serviço em primeiro plano (Android) para funcionar com a tela bloqueada.
- `lib/ui/`: telas (tema escuro, uma tela só).
