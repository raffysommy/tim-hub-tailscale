# Tailscale sul TIM Hub

🇬🇧 [English instructions](README.md)

Tailscale come subnet router su un TIM Hub con root e GUI Ansuel, **senza ricompilare il kernel**.

Il kernel del router non ha né TUN né WireGuard. Questa patch dà a `tailscaled` un'interfaccia di rete basata su `/dev/ppp`, che invece c'è:

| `--tun=` | Come funziona | Uso |
|---|---|---|
| `ppp-l2tp:NOME` | PPPoL2TP su UDP locale | il più veloce, usato qui |
| `ppp-pty:NOME` | PPP asincrono su pseudo-terminale | riserva, se manca `l2tp_ppp` |

> Progetto non ufficiale, non affiliato a Tailscale, a TIM, al produttore del router o alla GUI Ansuel. Provato su un solo router. Usalo a tuo rischio e assicurati prima di sapere come ripristinare il router.

## Contenuto

- `bin/`: `tailscaled` 1.106.7 già compilato per il router (ARMv5, virgola mobile software, CLI inclusa)
- `patches/`: la patch per Tailscale v1.106.7
- `router/`: servizio, regole firewall e script di disinstallazione
- `build.sh`: ricompila il binario
- `lab/`: prova completa in Docker su una tailnet privata, senza usare il router

## Prestazioni

Circa 45-50 Mbit/s tra un nodo remoto e la LAN, in entrambe le direzioni. Il limite è la CPU del router. La RAM usata è 25-40 MB.

## Installazione

Serve l'accesso root via SSH. Esegui questi comandi dal PC, nella cartella del repo, con i tuoi valori:

```sh
ROUTER=root@192.168.1.1
```

**1. Controlla i requisiti.** Servono `/dev/ppp`, almeno 60 MB liberi in `/overlay` e circa 100 MB di `MemAvailable`:

```sh
ssh $ROUTER 'ls /dev/ppp; df -h /overlay; grep MemAvailable /proc/meminfo; lsmod | grep l2tp_ppp'
```

**2. Copia i file** (con `tar`, perché il router può non avere SFTP):

```sh
(cd bin && sha256sum -c SHA256SUMS)
ssh $ROUTER 'mkdir -p /overlay/tailscale/state && chmod 700 /overlay/tailscale /overlay/tailscale/state'
tar -C router -cf - . | ssh $ROUTER 'tar -C /overlay/tailscale -xf -'
ssh $ROUTER 'cat > /overlay/tailscale/tailscaled' < bin/tailscaled-1.106.7-timhub-armv5
```

**3. Attiva il servizio**, sul router:

```sh
cd /overlay/tailscale
chown -R root:root . && chmod 700 . && chmod 755 tailscaled ts *.sh
ln -sf tailscaled tailscale
mv tailscale-ppp.init /etc/init.d/tailscale-ppp && chmod 755 /etc/init.d/tailscale-ppp
/etc/init.d/tailscale-ppp enable
/etc/init.d/tailscale-ppp start
```

**4. Entra nella tailnet**, sul router. Metti la sottorete della tua LAN, poi apri il link mostrato:

```sh
/overlay/tailscale/ts up --hostname timhub --netfilter-mode=off --accept-dns=false \
  --accept-routes=false --advertise-routes=192.168.1.0/24
/overlay/tailscale/ts set --auto-update=false
```

**5. Nella console di Tailscale**, approva la rotta sul nuovo nodo. Scegli **Disable key expiry** se non vuoi rifare il login periodicamente.

> Lascia spento l'aggiornamento automatico: la versione ufficiale non funziona senza TUN.

## Uso

```sh
/overlay/tailscale/ts status              # la normale CLI di tailscale
/etc/init.d/tailscale-ppp stop            # lo ferma e toglie le sue regole firewall
/etc/init.d/tailscale-ppp start
tail -f /tmp/tailscale-ppp/log
sh /overlay/tailscale/uninstall.sh        # rimuove tutto dal router
```

Dopo la disinstallazione cancella anche il nodo dalla console.

## Come si comporta

- **Avvio:** parte 60 secondi dopo che gli script di init lo raggiungono, quindi dopo un riavvio aspetta qualche minuto.
- **Protezione all'avvio:** dopo due avvii di fila senza 10 minuti stabili resta spento, per non bloccare il router in un ciclo di riavvii. Si riattiva con `start`.
- **Memoria:** si ferma per 5 minuti se restano meno di 40 MB disponibili.
- **Flash:** in `/overlay` sta solo il necessario; log e cache sono in RAM. Non riempire `/overlay`.
- **Firewall:** le sue regole hanno il commento `tailscale-ppp` e vengono ricontrollate ogni 15 secondi. Permettono alla tailnet di raggiungere la LAN; per limitare chi può farlo usa le ACL di Tailscale.
- **Porta UDP 41642 invece di 41641:** se un PC della LAN usa Tailscale sulla porta standard, i due possono scontrarsi nel NAT del router e il traffico in entrata rallenta molto. Per cambiarla modifica sia `run.sh` sia `rules.sh`.

## Limiti

- La tailnet raggiunge la LAN, ma i dispositivi della LAN **non** raggiungono le altre sottoreti della tailnet. Attivare `--accept-routes` richiede altre regole e attenzione alle sottoreti sovrapposte.
- Il traffico verso la LAN è mascherato: i dispositivi vedono come sorgente l'IP del router.
- Sotto carico il kernel può scrivere avvisi `blog_link`. La causa è ignota e non si è visto alcun effetto.
- Stabilità a lungo termine e telefonate sotto carico non sono state verificate.

## Compilare e provare

Servono Git e Go (la versione giusta viene scaricata da sola). Per il laboratorio anche Docker, Python 3 e `/dev/ppp` sul PC.

```sh
./build.sh          # build/tailscaled, per il router
./build.sh lab      # binari amd64 per il laboratorio
./lab/run.sh        # circa 40 secondi, pulisce da solo
```

La build è riproducibile: con la stessa versione di Go, `build/tailscaled` dovrebbe avere l'hash indicato in `bin/SHA256SUMS`.

## Aggiornare Tailscale

1. Adatta la patch alla nuova versione e salvala come `patches/tailscale-vX.Y.Z-ppp.patch`. Aggiunge `net/tstun/ppp_linux.go` e un piccolo aggancio in `net/tstun/tun.go`. L'interfaccia `tun.Device` può cambiare tra versioni.
2. Esegui `VERSION=X.Y.Z ./build.sh`, poi `VERSION=X.Y.Z ./build.sh lab` e `./lab/run.sh`.
3. Copia il binario e scambialo, tenendo il vecchio e il suo stato per poter tornare indietro:

```sh
ssh $ROUTER 'cat > /overlay/tailscale/tailscaled.new' < build/tailscaled
```

```sh
# sul router
cd /overlay/tailscale && chmod 755 tailscaled.new && ./tailscaled.new --version
/etc/init.d/tailscale-ppp stop
cp state/tailscaled.state state/tailscaled.state.old
mv tailscaled tailscaled.old && mv tailscaled.new tailscaled
/etc/init.d/tailscale-ppp start
```

Non farlo mentre sei collegato attraverso Tailscale stesso: durante lo scambio la connessione cade.

## Licenza

Patch e script sono distribuiti con licenza BSD a 3 clausole, vedi `LICENSE`. Tailscale usa la stessa licenza, vedi `LICENSE.tailscale`. Le licenze delle librerie incluse nel binario sono elencate nel [repository di Tailscale](https://github.com/tailscale/tailscale/tree/v1.106.7/licenses).
