# Impressores CPNL

Aplicació d'escriptori escrita en Windows PowerShell 5.1 i WPF per consultar les impressores de GLPI i
administrar les cues d'impressió de l'equip Windows on s'executa.

## Què fa

- Consulta GLPI i presenta les impressores agrupades per ubicació, amb cerca per ubicació, població,
  adreça, edifici, sala, nom, model, fabricant, IP, número de sèrie i comentaris.
- Mostra només les ubicacions amb impressores visibles, pel seu nom i en ordre jeràrquic; les
  impressores sense IP es mostren com a no disponibles quan s'activa «Mostra les que no tenen IP».
  Permet filtrar per població, adreça, SEU (`building`) i CPNL (`room`).
- Identifica la ubicació de l'usuari que té oberta la sessió Windows i destaca les impressores d'aquella seu.
- Permet filtrar per ubicació i marca, amagar les ja instal·lades i seleccionar impressores sense IP
  vàlida per inspeccionar-les (no es poden instal·lar fins que GLPI tingui una IPv4 vàlida).
- Instal·la el controlador si no és present, crea un port Standard TCP/IP i afegeix la cua local.
- Mostra les cues instal·lades, permet eliminar-les i, quan és possible, corregir el controlador Sharp segons
  el model de GLPI.
- Mostra els controladors genèrics disponibles per marca.
- A les Sharp compatibles, activa les preferències de retenció i configura el codi d'usuari.

No modifica registres de GLPI ni administra impressores remotes: les operacions d'instal·lació, canvi i
eliminació afecten l'equip local.

## Requisits

- Windows amb Windows PowerShell 5.1 i escriptori interactiu (WPF).
- Privilegis d'administrador per instal·lar controladors, ports i impressores. Si s'inicia sense elevació,
  l'script torna a obrir-se amb UAC. Si s'accepta amb un compte administrador diferent, les preferències
  personals continuen adreçant-se al SID de l'usuari de l'escriptori.
- Accés de xarxa a GLPI i un compte/token API autoritzat per llegir usuaris, ubicacions i impressores.
- Paquets de controladors descomprimits a `Drivers\<MARCA>` quan no hi ha el controlador al Windows.
  Calen INF compatibles amb l'arquitectura nativa del sistema.

## Estructura de la carpeta

```text
ImpressoresCPNL.ps1          Aplicació PowerShell i configuració predeterminada
ImpressoresCPNL.exe          Executable distribuït; la relació amb el codi/font de compilació no és documentada
config.json                  Configuració local opcional; exclosa de Git per .gitignore
Drivers\
  CANON\                     Paquet i instruccions del controlador Canon
  Epson\                     Paquet i instruccions del controlador Epson
  HP\                        Paquet i instruccions del controlador HP
  LEXMARK\                   Paquet i instruccions del controlador Lexmark
  Ricoh\                     Paquet i instruccions del controlador Ricoh
  Sharp\                     Paquet i instruccions dels controladors Sharp
GLPI API Documentation.md    Documentació de referència de l'API
ImpressoresSEU.ico           Recurs d'icona
*.xlsx                       Fulls de càlcul auxiliars distribuïts amb el projecte
README.md                    Aquest document
```

El codi de l'aplicació llegeix `ImpressoresCPNL.ps1`, `config.json` si existeix i els INF sota la carpeta
de controladors configurada. No carrega els fitxers `.xlsx`, l'ICO ni la documentació API durant l'execució.
Les carpetes de marca són insensibles a majúscules/minúscules a Windows; han de coincidir amb la clau
`clau` configurada per a la marca.

## Configuració

Els valors predeterminats són dins `ImpressoresCPNL.ps1`. Un `config.json` al mateix directori pot
sobreescriure'ls. No cal incloure les claus que no es volen canviar. La combinació és superficial:
les propietats de primer nivell es substitueixen senceres, excepte `glpi`, que combina les propietats
individuals; si se substitueix `marques`, cal proporcionar-hi tota la llista desitjada.

Exemple només amb valors ficticis:

```json
{
  "glpi": {
    "baseUrl": "https://glpi.example.invalid/apirest.php",
    "userToken": "<TOKEN_USUARI_DE_PROVA>",
    "appToken": "<APP_TOKEN_DE_PROVA>",
    "pageSize": 50
  },
  "carpetaControladors": "Drivers",
  "prefixPort": "IP_"
}
```

No substitueixis els marcadors per tokens reals en aquest document ni en exemples compartits. `config.json`
és text pla i està exclòs de Git; protegeix-ne les ACL i no el publiquis.

### Paràmetres de configuració

| Clau | Per a què serveix i valor predeterminat |
|---|---|
| `titol` | Predeterminat `Impressores CPNL`. Text previst per al títol; el codi actual manté el títol de finestra fix a l'XAML i no llegeix aquesta clau. |
| `glpi.baseUrl` | URL base absoluta de l'API, incloent el prefix d'API (p. ex. `https://glpi.example.invalid/apirest.php`). |
| `glpi.userToken` | Token d'usuari API; valor predeterminat buit. |
| `glpi.appToken` | App-Token opcional quan la instància de GLPI el requereix; valor predeterminat buit. |
| `glpi.pageSize` | Registres per pàgina; predeterminat 50. S'accepten enters positius i es limita a 990; un valor absent/no positiu conserva 50. |
| `carpetaControladors` | Directori de paquets, relatiu a l'script o absolut; predeterminat `drivers`. |
| `requereixSignatura` | Si és `true`, el procés elevat es torna a obrir amb política `AllSigned`; si és `false`, amb `Bypass` (predeterminat). No substitueix una política corporativa d'execució. |
| `prefixPort` | Prefix del nom del port TCP/IP creat; predeterminat `IP_`, seguit de l'adreça IP. |
| `minutsInactivitat` | Valor predeterminat 3, però el codi actual no el consulta ni aplica cap tancament per inactivitat. |
| `modelsNoValids` | Predeterminat `["Sense resposta", "Model no trobat", "Model il", "Model ilÂ"]`. Valors inicials de model no informatius que no s'usen per generar el nom. |
| `sinonims` | Objecte `terme: substitució` per expandir consultes de cerca; predeterminat `cnlb` → `cnl de barcelona`. |
| `impressoresDeSistema` | Patrons PowerShell (`-like`) dels noms protegits/ocults de la vista d'eliminació: `Microsoft Print to PDF`, `Microsoft XPS Document Writer`, `Fax`, `OneNote*`, `Send To OneNote*` i `Adobe PDF`. |
| `marques` | Llista de definicions de marques explicada a continuació. La llista predeterminada inclou Sharp, HP, Epson, Lexmark, Canon i Ricoh. |

Cada objecte de `marques` té aquests camps:

| Camp | Significat |
|---|---|
| `clau` | Identificador tècnic i nom de la subcarpeta del controlador, p. ex. `SHARP`. |
| `nom` | Nom que es mostra a la interfície. |
| `detectar` | Expressions regulars cercades al fabricant, model i nom de GLPI per detectar la marca. |
| `controladors` | Patrons PowerShell (`-like`, amb comodins) dels noms de controlador acceptats com a instal·lats o dels noms a resoldre a l'INF. |
| `patroModel` | Expressió regular opcional per extreure una família/model concret de les dades GLPI. |
| `controladorPerModel` | Plantilla opcional del nom exacte del controlador; `{model}` se substitueix pel model extret. |
| `retencio` | Opcional. Metadades per modificar les preferències Sharp: `descripcio` és informativa; `dmDriverExtra`, `offsetSignatura`, `signatura`, `offsetFlags`, `mascaraFlags`, `offsetMode` i `valorMode` descriuen el format binari específic del controlador. |
| `descarrega` | URL oberta pel botó de descàrrega de la vista de controladors. |
| `nota` | Descripció del controlador genèric que es mostra a la interfície i als errors. |

Les claus de `retencio` no són offsets universals de Windows. Només s'ha d'usar una combinació validada
per a la versió exacta del controlador; l'aplicació comprova la mida de l'extensió i la signatura abans
d'escriure-hi.

Valors de detecció/controlador per defecte (els patrons són expressions regulars a `detectar` i patrons
PowerShell a `controladors`):

| `clau` | `detectar` | Patrons `controladors` | Model específic | `descarrega` i `nota` predeterminats |
|---|---|---|---|---|
| `SHARP` | `sharp` | `SHARP UD3*`, `SHARP BP-70C31 PCL6`, `SHARP BP-* PCL6`, `SHARP * PCL6` | `BP-[A-Z0-9]+` → `SHARP {model} PCL6` | [Pàgina Sharp](https://global.sharp/restricted/print/search/detail/018126/download.html?view=3) — PCL6 família BP |
| `HP` | `\bhp\b`, `laserjet`, `officejet`, `hewlett` | `HP Universal Printing PCL 6*`, `HP Universal Printing PCL6*`, `HP Smart Universal Printing*` | Cap. | [HP UPD](https://www.hp.com/go/upd) — Universal Print Driver PCL 6 |
| `EPSON` | `epson` | `EPSON Universal Print Driver*`, `EPSON Universal*` | Cap. | [Epson](https://www.epson.eu/support?productID=27716) — Universal Print Driver (PCL) |
| `LEXMARK` | `lexmark` | `Lexmark Universal v2 XL*`, `Lexmark Universal v4 XL*`, `Lexmark Universal*XL*` | Cap. | [Lexmark](https://www.lexmark.com/en_gb/support/universal-print-driver.html) — Universal Print Driver v2, PCL XL |
| `CANON` | `canon`, `imagerunner`, `\bi-?sensys\b` | `Canon Generic Plus PCL6*`, `Canon Generic Plus UFR II*`, `Canon Generic PCL6*` | Cap. | [Canon](https://tw.canon/en/support/0101228401) — Generic Plus PCL6 |
| `RICOH` | `ricoh` | `PCL6 Driver for Universal Print*`, `RICOH PCL6 UniversalDriver*`, `RICOH PCL6 V4 UniversalDriver*` | Cap. | [Ricoh](https://support.ricoh.com/bb/html/dr_ut_e/sav/model/mpc60/mpc60en.htm) — PCL6 Driver for Universal Print |

La configuració Sharp predeterminada valida `dmDriverExtra=4872` i la signatura ASCII `SU3E`, i modifica
els bytes als offsets configurats (`offsetSignatura=248`, `offsetFlags=640`, `offsetMode=642`) amb
`mascaraFlags=72` i `valorMode=2`. Aquests valors pertanyen al format específic del driver, no són
paràmetres portables a altres marques ni versions.

### Variables d'entorn

Només aquestes variables d'entorn pròpies tenen efecte; si no són buides, prevalen sobre les claus GLPI
de `config.json`:

| Variable | Contingut |
|---|---|
| `GLPI_BASE_URL` | URL base fictícia de l'API, per exemple `https://glpi.example.invalid/apirest.php`. |
| `GLPI_USER_TOKEN` | Marcador de token d'usuari API, p. ex. `<TOKEN_USUARI>`. |
| `GLPI_APP_TOKEN` | Marcador d'App-Token, p. ex. `<APP_TOKEN>`; opcional si GLPI no el requereix. |

Per exemple, en una sessió PowerShell de prova, substitueix els marcadors per credencials de prova fora
d'aquest repositori:

```powershell
$env:GLPI_BASE_URL = 'https://glpi.example.invalid/apirest.php'
$env:GLPI_USER_TOKEN = '<TOKEN_USUARI_DE_PROVA>'
$env:GLPI_APP_TOKEN = '<APP_TOKEN_DE_PROVA>'
```

Una finestra UAC amb credencials d'un altre compte pot no heretar variables limitades a l'usuari original;
`config.json` és l'alternativa de configuració local, però no una volta segura per emmagatzemar secrets.

## Integració amb GLPI

Les peticions són GET. L'aplicació inicia una sessió amb `user_token` i, si està configurat, `App-Token`;
afegeix el `Session-Token` retornat a les consultes i intenta tancar la sessió amb `killSession` encara que
una lectura falli.

| Ruta consultada | Ús |
|---|---|
| `/initSession` | Iniciar la sessió API. |
| `/User/?searchText[name]=<login>` (amb `range` si cal) | Cercar el compte de l'usuari de l'escriptori. |
| `/User/<id>?expand_dropdowns=true` | Llegir-ne `comment` i `locations_id`. |
| `/Location/?expand_dropdowns=false&get_hateoas=false&range=<inici>-<final>` | Llegir una sola vegada les ubicacions i els seus camps (`id`, `name`, `locations_id`, `level`, `town`, `address`, `building`, `room`, entre d'altres). |
| `/Printer/?expand_dropdowns=true&get_hateoas=true&with_networkports=true&range=<inici>-<final>` | Llegir impressores, desplegables, ports de xarxa i pàgines del catàleg; usar l'enllaç HATEOAS `Location` per relacionar cada impressora amb l'ID d'ubicació. |
| `/killSession` | Tancar la sessió temporal. |

Per funcionar, el compte API ha de poder iniciar sessió i llegir el registre `User` corresponent i els
catàlegs `Location` i `Printer`, incloses les dades relacionades de fabricant, model i ports de xarxa.
També cal que l'App-Token sigui admès si la instància el requereix. Els noms exactes dels permisos/perfils
varien segons la versió i configuració de GLPI; cal confirmar-los amb l'administrador de la instància.

Les dades utilitzades són:

- Usuari: `name` per trobar el login, `comment` com a possible codi Sharp i `locations_id` per determinar
  la seu recomanada.
- Ubicació: `id`, `name`, `locations_id` (ID del pare), `level`, `town`, `address`, `building` i `room`.
  La llista omet l'arrel `CPNL`, mostra només `name` de les ubicacions amb impressores i s'ordena per jerarquia.
- Impressora: `id`, `name`, ubicació (ID extret de l'enllaç HATEOAS `Location`), fabricant
  (`manufacturer_id`/variants), model (`printermodels_id`/variants), IP (propietats `network_ip` i altres
  propietats de xarxa que continguin una IPv4), `serial` i comentaris (`comments`/variants).
- El comentari de la impressora es mostra i es pot cercar; s'inclou al nom local de Windows. Les adreces
  sense IPv4 vàlida es poden veure però no instal·lar.
- La cerca ignora majúscules/minúscules i accents; els filtres de població, adreça, SEU i CPNL accepten
  fragments de text (`town`, `address`, `building` i `room`).
- El codi del comentari de l'usuari només s'accepta si compleix `^[\w.@-]{1,32}$`. Un codi desat
  localment té prioritat sobre el de GLPI.

La consulta d'impressores fa servir paginació `range` i valida `Content-Range`, l'offset, el total i el
nombre d'elements de cada resposta. Si el total canvia mentre es consulta el catàleg, es demana repetir
l'operació en lloc de presentar una llista parcial com si fos completa.

## Execució

Des d'una consola Windows PowerShell 5.1 situada a la carpeta del projecte:

```powershell
powershell.exe -NoProfile -STA -File .\ImpressoresCPNL.ps1
```

Desa `ImpressoresCPNL.ps1` com a UTF-8 amb BOM. Windows PowerShell 5.1 pot llegir caràcters accentuats de
fitxers UTF-8 sense BOM com si fossin text ANSI i mostrar-los incorrectament.

Si cal, UAC demanarà elevació. La sessió WPF es manté interactiva. A la finestra:

1. A **Afegir impressores**, filtra la llista i selecciona les cues desitjades.
2. Si GLPI no ha identificat la marca, tria-la a la fila abans d'instal·lar.
3. Prem **Instal·la les seleccionades** i revisa els errors per fila.
4. A **Instal·lades a l'equip**, es poden actualitzar, corregir el controlador Sharp, canviar el codi Sharp
   o esborrar cues. Les cues marcades com a sistema no s'eliminen des d'aquesta aplicació.

El codi del Sharp queda guardat per a l'usuari de l'escriptori i s'aplica a les cues Sharp locals. El botó
**Codi Sharp** el propaga a totes les cues locals que fan servir un controlador identificat com a Sharp.

## Compilació

El repositori conté `ImpressoresCPNL.exe`, però no hi consta el codi del compilador, la versió emprada ni
la comanda que el genera. Per tant, no es pot documentar una compilació reproduïble sense aquesta
informació. Consulteu les preguntes pendents al final abans de regenerar o distribuir l'executable.

## Proves

No hi ha una suite automatitzada documentada al repositori. Com a mínim, valida la sintaxi sense executar
l'aplicació ni contactar amb GLPI:

```powershell
$tokens = $null
$errors = $null
[System.Management.Automation.Language.Parser]::ParseFile(
    (Resolve-Path .\ImpressoresCPNL.ps1),
    [ref]$tokens,
    [ref]$errors
) | Out-Null
$errors
```

Una sortida buida de `$errors` indica que el parser no ha trobat errors sintàctics. Per a una prova
d'integració, usa un compte GLPI de prova amb permisos només de lectura i una impressora de laboratori:

1. Comprova l'autenticació, la cerca de l'usuari i que la paginació arribi al total esperat.
2. Verifica una impressora amb IP vàlida, una sense IP i una ubicació diferent de la de l'usuari.
3. Abans d'instal·lar, verifica que l'INF sigui del fabricant/model i arquitectura correctes.
4. Comprova la cua, el port, el controlador i, en Sharp, les preferències abans de provar una pàgina.
5. Elimina només la cua de prova i comprova que el port s'esborri si no és compartit.

Les proves d'instal·lació/esborrat modifiquen Windows i requereixen elevació; no les facis en equips de
producció sense autorització.

## Controladors i noves marques/models

Els paquets han d'estar descomprimits. L'aplicació cerca recursivament fitxers `.inf` a
`Drivers\<MARCA>`, comprova l'arquitectura del INF i busca-hi els noms definits a `controladors`.
Si el controlador ja està instal·lat, reutilitza'l. Si no, el registra amb `pnputil` i el crea amb
PrintManagement. Un executable/ZIP del fabricant no és suficient mentre no se n'hagin extret els INF.

| Marca | Controlador esperat | Carpeta |
|---|---|---|
| Sharp | SHARP PCL6; per a la família BP s'escull el nom específic del model | `Drivers\Sharp` |
| HP | HP Universal Print Driver PCL 6 | `Drivers\HP` |
| Epson | Epson Universal Print Driver (PCL) | `Drivers\Epson` |
| Lexmark | Lexmark Universal v2 XL | `Drivers\LEXMARK` |
| Canon | Canon Generic Plus PCL6 | `Drivers\CANON` |
| Ricoh | PCL6 Driver for Universal Print | `Drivers\Ricoh` |

Per afegir una marca:

1. Obté un paquet de controlador compatible i autoritzat pel fabricant i descomprimeix-lo a
   `Drivers\<CLAU>`. Conserva l'estructura del paquet perquè els INF puguin localitzar els seus fitxers.
2. Afegeix una definició a `marques` amb clau, nom, expressions de detecció, patrons dels noms de driver,
   URL i nota. Els patrons de detecció són expressions regulars; els noms de driver fan servir comodins
   PowerShell.
3. Comprova que els noms de controlador publicats als INF coincideixin amb `controladors` i que el paquet
   contingui seccions per a l'arquitectura necessària.
4. Si el model necessita un driver concret, configura `patroModel` i `controladorPerModel`. Sense aquests
   camps s'usa el controlador genèric.
5. No defineixis `retencio` per a una altra marca sense offsets documentats i validats del seu DEVMODE.
6. Prova detecció, instal·lació i retirada en una màquina de laboratori abans de distribuir-ho.

Els paquets actuals i les pàgines d'origen també s'indiquen als fitxers `LLEGEIX-ME.txt` de les carpetes
de drivers i a la configuració de marca del script.

## Registre i errors habituals

El registre és:

```text
%ProgramData%\CPNLImpressores\registre.log
```

Inclou data, usuari de l'escriptori, compte administrador del procés i accions/errors. Revisa'l abans de
compartir-lo: pot contenir noms de cues, IP, missatges de GLPI i altres dades operatives.

| Símptoma | Què cal comprovar |
|---|---|
| No es pot contactar amb GLPI / URL invàlida | URL base, DNS, connectivitat i certificat TLS; la URL ha d'incloure el prefix API i usar `http` o `https`. |
| Error d'autenticació | `user_token`, App-Token si és requerit, accés del compte API i permisos de lectura de User/Printer. |
| No hi ha `Content-Range` vàlid o les pàgines no quadren | Resposta/proxy de l'API i registres que s'estiguin canviant durant la consulta. |
| Impressora amb estat «Sense IP» | Revisa la IP/port de xarxa de l'actiu a GLPI i que sigui una IPv4. |
| Falta el controlador o no es troba un INF | Paquet descomprimit a la carpeta de la clau exacta, INF de l'arquitectura correcta i noms INF que coincideixin amb els patrons. |
| UAC cancel·lat o accés denegat | Inicia amb un compte amb permisos d'administrador; consulta també les polítiques d'elevació de l'organització. |
| Preferències Sharp no aplicades | El controlador/model pot tenir una versió o un format DEVMODE diferent; no es modifiquen offsets si no coincideixen la mida i la signatura. |
| No apareix la recomanació d'ubicació | Comprova `User.locations_id` i que l'usuari GLPI coincideixi amb el login de l'escriptori. |

## Seguretat i pendents

- Els tokens de GLPI es llegeixen de variables d'entorn o de `config.json`; aquest darrer és text pla.
  `config.json` és ignorat per Git, però això no el xifra ni protegeix les còpies de seguretat.
- El token de sessió només es manté en memòria durant la consulta i es fa servir per cridar `killSession`.
  Les peticions inclouen els tokens a les capçaleres; no s'han d'afegir a logs ni compartir-los.
- Configura HTTPS sempre que sigui possible. La implementació també accepta HTTP, que no protegeix les
  credencials ni les dades en trànsit.
- El codi Sharp es desa com a text al registre del perfil de l'usuari (`HKU\<SID>\Software\CPNLImpressores`)
  i a les preferències Sharp per cua. La interfície també el mostra al botó **Codi Sharp**. La protecció
  depèn dels permisos del perfil/registre de Windows.
- L'elevació permet instal·lar paquets de controlador, una operació privilegiada. Distribueix només INF
  verificats i controladors aprovats per l'organització. `requereixSignatura` controla la política indicada
  quan l'script es torna a obrir; no és per si sol un mecanisme de signatura ni d'integritat.
- Els errors d'API poden incloure contingut de resposta al registre; tracta el registre com a dada interna.
- No hi ha en aquest repositori un emmagatzematge xifrat de credencials, un procés de rotació de tokens,
  verificació automatitzada de paquets de drivers ni una pipeline de proves/compilació documentada.

## Preguntes pendents

1. Quin és el nom i la versió del compilador propi, on són les seves fonts/instruccions i quina comanda
   exacta genera `ImpressoresCPNL.exe`? L'executable distribuït correspon al `ImpressoresCPNL.ps1` actual?
2. Quins noms exactes de permisos/perfils de GLPI s'han de concedir a l'usuari API per a `User`, `Printer`
   i les relacions de xarxa en la instància desplegada?
3. Existeix un procediment aprovat d'allotjament dels tokens o de rotació que s'hagi de documentar en lloc
   de la configuració local en text pla?
