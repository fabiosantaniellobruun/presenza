<p align="center">
  <img src="docs/cover.gif" alt="Presenza: un fluido nero si chiude dai bordi sullo schermo di un Mac, poi sul nero si chiude un lucchetto" width="880">
</p>

# Presenza

**Il Mac si blocca quando ti alzi.**

Presenza è una piccola app per la barra dei menu di macOS. Guarda nella fotocamera e, quando non ti
vede più, fa uscire dal notch un avviso con il conto alla rovescia, poi blocca lo schermo. Se ti eri
solo girato un attimo, premi **Annulla**.

> L'interfaccia è in **italiano** e in **inglese**: segue la lingua del sistema, oppure la scegli
> nelle Impostazioni. [English README](README.md).

## Non è uno strumento di sicurezza

Presenza non rende il Mac più sicuro, e di falle ne ha parecchie, anche evidenti: riconosce *una*
persona, non *te*, quindi a chiunque si sieda davanti non dice niente; toccare tastiera o mouse
durante il conto alla rovescia annulla il blocco; e si può mettere in pausa o chiudere dalla barra
dei menu. Va presa per quello che è: una piccola utility simpatica per chi in ufficio si scorda spesso
di bloccare il computer e non vuole farsi fare scherzetti dal collega di passaggio, o lasciare in
vista le proprie cose sulla scrivania. Per proteggere davvero il Mac, bloccalo tu (Ctrl-Cmd-Q) e
imposta in Impostazioni di Sistema un tempo breve prima che si blocchi da solo.

## Requisiti

- macOS 14 Sonoma o successivo, su Mac con Apple silicon o Intel.
- Una fotocamera: quella del Mac o una esterna.

## Installazione

1. Scarica `Presenza-1.1.1.dmg` dall'[ultima release](https://github.com/fabiosantaniellobruun/presenza/releases/latest).
2. Aprilo e trascina **Presenza** in **Applicazioni**.
3. Avvia Presenza e consenti l'accesso alla fotocamera quando macOS lo chiede. Presenza vive nella
   barra dei menu, con l'icona di un occhio (non c'è l'icona nel Dock).

### Il primo avvio

Presenza non è firmata con un Developer ID di Apple (a pagamento): macOS non può verificarla e la
prima volta la blocca. Basta autorizzarla una volta:

1. Apri Presenza. macOS dice che non è stata aperta perché Apple non ha potuto verificarla: premi **Fine**.
2. Apri **Impostazioni di Sistema → Privacy e sicurezza** e scorri fino a *Sicurezza*: accanto a
   "Il Mac ha bloccato Presenza.app per garantire la sicurezza" premi **Apri comunque**, e conferma
   con la password o il Touch ID.

Oppure, dal Terminale, togli il segno di quarantena che il browser ha messo sul file scaricato:

```bash
xattr -dr com.apple.quarantine /Applications/Presenza.app
```

## Come si usa

- Mentre usi tastiera, mouse o trackpad la fotocamera resta spenta: sei lì. Si accende quando non li
  tocchi da 5 secondi, e una volta accesa lo resta per almeno 30.
- Quando la fotocamera non vede né la tua faccia né testa e spalle, in alto al centro compare
  **"Te ne stai andando?"** con i secondi che mancano. Negli ultimi tre un fluido nero si chiude dai
  bordi degli schermi verso il centro; sul nero un lucchetto si chiude con un clack, poi lo schermo si
  blocca. Con **Riduci movimento** attivo, al posto del fluido c'è una semplice dissolvenza.
- **Annulla** ferma il blocco e lascia stare per 30 secondi. Se torni davanti al Mac prima del blocco
  si ferma da solo; se tocchi tastiera o mouse, è come premere **Annulla**.
- Quando torni, sblocca il Mac come sempre: Touch ID, Apple Watch o password. Presenza non sblocca:
  macOS non lo permette, e non sarebbe sicuro, perché riconosce *una* persona, non *te*.
- Dal menu dell'occhio: **Pausa**, **Blocca ora** e **Impostazioni…**, dove scegli dopo quanti
  secondi bloccare (da 3 a 60, di base 8), la lingua e se aprire Presenza all'avvio del Mac.

## Privacy

Le immagini della fotocamera vengono analizzate sul Mac, una al secondo, con il framework Vision di
Apple. Non vengono salvate né inviate: Presenza non usa la rete. La fotocamera è spenta mentre usi
tastiera o mouse, a schermo bloccato e quando Presenza è in pausa. Di tastiera e mouse Presenza legge
solo da quanti secondi non li tocchi, mai che cosa scrivi.

## Disinstallare

Se l'avevi messa all'avvio del Mac, togli prima la spunta nelle Impostazioni. Poi esci da Presenza
dal menu dell'occhio e trascinala nel Cestino. Le preferenze si tolgono con
`defaults delete it.fabiosbruun.Presenza`.

## Compilare dal codice

Serve Xcode 26 o successivo (per `swiftc` e per `actool`, che compila l'icona).

```bash
./build.sh
```

crea `Presenza.app`, firmata ad hoc, e ne esegue il selftest.

```bash
./build.sh dmg
```

crea anche `dist/Presenza-<versione>.dmg`, da distribuire.

Il lucchetto è un video già pronto, `Lock.mov`. Per cambiarlo c'è il path tracer che lo ha generato,
[`tools/render-lock.swift`](tools/render-lock.swift) (serve ffmpeg).

## Licenza

[MIT](LICENSE) © 2026 Fabio Santaniello Bruun
