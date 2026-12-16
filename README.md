# Impressores CPNL

Aplicació PowerShell (un sol fitxer, `ImpressoresCPNL.ps1`) per afegir i esborrar impressores TCP/IP obtingudes directament de GLPI, amb l'aspecte de SIS Plan.

## Com s'obre

- Doble clic a `ImpressoresCPNL.ps1`.
- Si no s'executa com a administrador, es torna a obrir sola amb el **UAC**: hi poses les credencials d'administrador.
- També es pot elevar amb una regla d'**Endpoint Privilege Management** d'Intune per a `ImpressoresCPNL.ps1` signat.

La finestra té tres apartats:
- **Afegir impressores**: llista de GLPI agrupada per ubicació. Cerca per ubicació, nom, model o IP (p. ex. `cnl barcelona`, `gracia`, `10.129.221`), filtre per ubicació (barra lateral) i per marca. Marques les que vulguis i prems **Instal·la les seleccionades**.
- **Instal·lades a l'equip**: impressores de l'equip. Es poden esborrar; les Sharp amb un controlador que no és el del seu model surten marcades amb **Corregeix**. El botó **Codi Sharp** canvia el codi i l'aplica a totes les Sharp.
- **Controladors**: estat del controlador genèric de cada marca.

## Sharp: retenció i codi

En instal·lar una Sharp (o amb **Corregeix** / **Codi Sharp**):
- La impressora queda amb **Només retenir** i **Nom d'usuari** activats com a valors per defecte.
- El **codi** de l'usuari es demana un cop i es desa a `HKCU\Software\SHARP\<impressora>\printer_ui\job_control` de l'usuari que té la sessió oberta.

## Controladors genèrics (carpeta `drivers`)

Si l'equip ja té el controlador, es fa servir. Si no, es busca a `drivers\<MARCA>` i s'instal·la amb `pnputil`. Els paquets han d'estar **descomprimits** (amb els fitxers `.inf`).

| Carpeta | Controlador | On es descarrega |
|---|---|---|
| `drivers\SHARP` | SHARP PCL6 família BP (tria el controlador del model de GLPI) | https://global.sharp/restricted/print/search/detail/018126/download.html?view=3 |
| `drivers\HP` | HP Universal Print Driver PCL 6 | https://www.hp.com/go/upd |
| `drivers\EPSON` | Epson Universal Print Driver (PCL) | https://www.epson.eu/support?productID=27716 |
| `drivers\LEXMARK` | Lexmark Universal v2 XL | https://www.lexmark.com/en_gb/support/universal-print-driver.html |
| `drivers\CANON` | Canon Generic Plus PCL6 | https://tw.canon/en/support/0101228401 |
| `drivers\RICOH` | PCL6 Driver for Universal Print | https://support.ricoh.com |

## Configuració

La configuració general continua a `ImpressoresCPNL.ps1`. El fitxer `config.json` que hi ha al costat del script només ha d'incloure els valors que vulguis canviar; no cal copiar-hi tota la configuració. Les variables d'entorn tenen prioritat sobre els valors de `config.json`:
- `glpi.baseUrl` / `GLPI_BASE_URL`: URL de l'API, incloent-hi el camí de l'API (per exemple, `https://glpi.example.org/apirest.php`).
- `glpi.userToken` / `GLPI_USER_TOKEN`: `user_token` del compte API dedicat `sistemes.api`.
- `glpi.appToken` / `GLPI_APP_TOKEN`: App-Token, si la configuració de GLPI el requereix.
- `glpi.pageSize`: mida de pàgina de l'API (per defecte 50).

El `config.json` inicial ja inclou els camps GLPI buits; omple'l amb aquesta estructura:

```json
{
  "glpi": {
    "baseUrl": "https://glpi.example.org/apirest.php",
    "userToken": "posa-hi-el-user-token",
    "appToken": ""
  }
}
```

El token de configuració es desa en text pla: no comparteixis ni publiquis `config.json`. L'aplicació inicia una sessió API, envia el `Session-Token` a les peticions i la tanca amb `killSession`. Llegeix totes les impressores de GLPI amb paginació `range`; fa servir `name`, ubicació (`locations_id`), fabricant (`manufacturer_id`), model (`printermodel_id`), IP (`network_ip`), número de sèrie (`serial`) i comentaris (`comments`). Els comentaris es mostren i es poden cercar, però no s'afegeixen al nom de la impressora a Windows.

Si l'UAC s'obre amb un compte d'administrador diferent, les variables d'entorn limitades al teu compte poden no estar disponibles a l'aplicació elevada. `config.json` s'utilitza com a alternativa perquè és al costat del script.
- `carpetaControladors`: carpeta dels controladors (per defecte `drivers`).
- `sinonims`: abreviatures per a la cerca (p. ex. `cnlb` → `cnl de barcelona`).
- `marques`: paraules per detectar la marca, controladors genèrics, pàgina de descàrrega i, per a Sharp, retenció.
- `requereixSignatura`: posa-ho a `true` després de signar amb `Signar-Scripts.ps1`.

## Registre

Cada acció queda a `%ProgramData%\CPNLImpressores\registre.log`, amb l'usuari i el compte que ha elevat.

## Fitxers

- `ImpressoresCPNL.ps1`: l'aplicació.
- `Drivers\<MARCA>`: controladors genèrics descomprimits.
