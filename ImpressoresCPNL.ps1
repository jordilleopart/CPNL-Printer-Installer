#Requires -Version 5.1
<#
.SYNOPSIS
    Gestiona les impressores de xarxa de GLPI en un equip Windows.

.DESCRIPTION
    Aplicació d'escriptori PowerShell/WPF per consultar GLPI i administrar impressores al Windows local.
    Agrupa i filtra les impressores de GLPI, recomana les de la ubicació de l'usuari, permet instal·lar-les
    com a impressores Standard TCP/IP, i mostra/actualitza/elimina les instal·lades i comprova controladors.
    Per a Sharp, selecciona el controlador de model quan el patró de model ho permet i configura les
    preferències de retenció i el codi d'usuari a les preferències del controlador i al registre de l'usuari.
    Necessita Windows PowerShell 5.1, sessió d'escriptori interactiva i privilegis d'administrador.
    La configuració predeterminada és al script; config.json, si existeix al costat, la sobreescriu.
    GLPI_BASE_URL, GLPI_USER_TOKEN i GLPI_APP_TOKEN tenen prioritat sobre els valors de config.json.

.NOTES
    Dependències: Windows PowerShell 5.1, WPF i PrintManagement (integrats a Windows).
    Efectes: requereix elevació per gestionar impressores/controladors; consulta GLPI per HTTPS/HTTP segons
    l'URL configurada; escriu el registre i preferències al registre de Windows.
    Registre: %ProgramData%\CPNLImpressores\registre.log.
#>
$ErrorActionPreference = 'Stop'
$Carpeta = $PSScriptRoot
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

# ============================================================ CONFIGURACIÓ ==
# Els offsets de retenció descriuen l'extensió privada del DEVMODE Sharp:
# només s'escriuen després de validar-ne dmDriverExtra i la signatura, ja que depenen del controlador.
$ConfigIncrustada = @'
{
  "titol": "Impressores CPNL",
  "glpi": {
    "baseUrl": "",
    "userToken": "",
    "appToken": "",
    "pageSize": 50
  },
  "carpetaControladors": "drivers",
  "requereixSignatura": false,
  "prefixPort": "IP_",
  "minutsInactivitat": 3,

  "modelsNoValids": ["Sense resposta", "Model no trobat", "Model il", "Model ilÂ"],

  "sinonims": {
    "cnlb": "cnl de barcelona"
  },

  "impressoresDeSistema": [
    "Microsoft Print to PDF",
    "Microsoft XPS Document Writer",
    "Fax",
    "OneNote*",
    "Send To OneNote*",
    "Adobe PDF"
  ],

  "marques": [
    {
      "clau": "SHARP",
      "nom": "Sharp",
      "detectar": ["sharp"],
      "controladors": ["SHARP UD3*", "SHARP BP-70C31 PCL6", "SHARP BP-* PCL6", "SHARP * PCL6"],
      "patroModel": "BP-[A-Z0-9]+",
      "controladorPerModel": "SHARP {model} PCL6",
      "retencio": {
        "descripcio": "Només retenir + Nom d'usuari activat (preferències del controlador SHARP PCL6 família BP)",
        "dmDriverExtra": 4872,
        "offsetSignatura": 248,
        "signatura": "SU3E",
        "offsetFlags": 640,
        "mascaraFlags": 72,
        "offsetMode": 642,
        "valorMode": 2
      },
      "descarrega": "https://global.sharp/restricted/print/search/detail/018126/download.html?view=3",
      "nota": "SHARP PCL6 de la família BP (un paquet per a tots els models BP; es tria el del model de GLPI)"
    },
    {
      "clau": "HP",
      "nom": "HP",
      "detectar": ["\\bhp\\b", "laserjet", "officejet", "hewlett"],
      "controladors": ["HP Universal Printing PCL 6*", "HP Universal Printing PCL6*", "HP Smart Universal Printing*"],
      "descarrega": "https://www.hp.com/go/upd",
      "nota": "HP Universal Print Driver (UPD) PCL 6"
    },
    {
      "clau": "EPSON",
      "nom": "Epson",
      "detectar": ["epson"],
      "controladors": ["EPSON Universal Print Driver*", "EPSON Universal*"],
      "descarrega": "https://www.epson.eu/support?productID=27716",
      "nota": "Epson Universal Print Driver (PCL)"
    },
    {
      "clau": "LEXMARK",
      "nom": "Lexmark",
      "detectar": ["lexmark"],
      "controladors": ["Lexmark Universal v2 XL*", "Lexmark Universal v4 XL*", "Lexmark Universal*XL*"],
      "descarrega": "https://www.lexmark.com/en_gb/support/universal-print-driver.html",
      "nota": "Lexmark Universal Print Driver v2, PCL XL"
    },
    {
      "clau": "CANON",
      "nom": "Canon",
      "detectar": ["canon", "imagerunner", "\\bi-?sensys\\b"],
      "controladors": ["Canon Generic Plus PCL6*", "Canon Generic Plus UFR II*", "Canon Generic PCL6*"],
      "descarrega": "https://tw.canon/en/support/0101228401",
      "nota": "Canon Generic Plus PCL6"
    },
    {
      "clau": "RICOH",
      "nom": "Ricoh",
      "detectar": ["ricoh"],
      "controladors": ["PCL6 Driver for Universal Print*", "RICOH PCL6 UniversalDriver*", "RICOH PCL6 V4 UniversalDriver*"],
      "descarrega": "https://support.ricoh.com/bb/html/dr_ut_e/sav/model/mpc60/mpc60en.htm",
      "nota": "Ricoh PCL6 Driver for Universal Print"
    }
  ]
}
'@
$fitxerConfig = Join-Path $Carpeta 'config.json'
<#
.SYNOPSIS
Combina la configuració incrustada amb les substitucions del fitxer JSON.
.PARAMETER Defaults
Configuració base ja descodificada des del JSON incrustat.
.PARAMETER Overrides
Objecte JSON de substitucions llegit de config.json.
.OUTPUTS
System.Management.Automation.PSCustomObject. Configuració combinada.
.NOTES
Efectes laterals: modifica l'objecte Defaults; no llegeix ni escriu fitxers.
#>
function Merge-Config($Defaults, $Overrides) {
    if ($Overrides -isnot [System.Management.Automation.PSCustomObject]) {
        throw "El fitxer config.json ha de contenir un objecte JSON."
    }
    foreach ($property in $Overrides.PSObject.Properties) {
        if ($property.Name -eq 'glpi') {
            if ($property.Value -isnot [System.Management.Automation.PSCustomObject]) {
                throw "La configuració 'glpi' de config.json ha de ser un objecte JSON."
            }
            foreach ($setting in $property.Value.PSObject.Properties) {
                $Defaults.glpi | Add-Member -MemberType NoteProperty -Name $setting.Name -Value $setting.Value -Force
            }
        }
        else {
            $Defaults | Add-Member -MemberType NoteProperty -Name $property.Name -Value $property.Value -Force
        }
    }
    return $Defaults
}

$Config = $ConfigIncrustada | ConvertFrom-Json
if (Test-Path -LiteralPath $fitxerConfig) {
    $Overrides = Get-Content -LiteralPath $fitxerConfig -Raw -Encoding UTF8 | ConvertFrom-Json
    $Config = Merge-Config -Defaults $Config -Overrides $Overrides
}

<#
.SYNOPSIS
Resol una ruta relativa respecte a la carpeta del script.
.PARAMETER Ruta
Ruta absoluta o relativa que cal resoldre.
.OUTPUTS
System.String. Ruta resultant sense barra final.
.NOTES
Efectes laterals: cap.
#>
function Resoldre-Ruta([string]$Ruta) {
    if ([System.IO.Path]::IsPathRooted($Ruta)) { return $Ruta.TrimEnd('\') }
    return (Join-Path $Carpeta $Ruta).TrimEnd('\')
}
$GlpiBaseUrl = if (-not [string]::IsNullOrWhiteSpace($env:GLPI_BASE_URL)) { $env:GLPI_BASE_URL.TrimEnd('/') } else { [string]$Config.glpi.baseUrl }
$GlpiUserToken = if (-not [string]::IsNullOrWhiteSpace($env:GLPI_USER_TOKEN)) { $env:GLPI_USER_TOKEN.Trim() } else { [string]$Config.glpi.userToken }
$GlpiAppToken = if (-not [string]::IsNullOrWhiteSpace($env:GLPI_APP_TOKEN)) { $env:GLPI_APP_TOKEN.Trim() } else { [string]$Config.glpi.appToken }
$GlpiPageSize = 50
if ($Config.glpi.pageSize -and [int]$Config.glpi.pageSize -gt 0) { $GlpiPageSize = [Math]::Min([int]$Config.glpi.pageSize, 990) }
$Controladors = Resoldre-Ruta $Config.carpetaControladors

# =============================================================== ELEVACIÓ ==
$identitat = [System.Security.Principal.WindowsIdentity]::GetCurrent()
$esAdmin = (New-Object System.Security.Principal.WindowsPrincipal $identitat).IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $esAdmin) {
    try {
        # L'administració d'impressores i controladors és una operació de sistema; reiniciar el mateix script
        # preserva el camí d'execució WPF a STA i delega el consentiment a UAC en lloc d'amagar la fallada.
        $politica = $(if ($Config.requereixSignatura) { 'AllSigned' } else { 'Bypass' })
        $arguments = '-NoProfile -ExecutionPolicy {0} -STA -WindowStyle Hidden -File "{1}"' -f $politica, $PSCommandPath
        Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $arguments -Verb RunAs | Out-Null
    } catch {
        $text = $_.Exception.Message
        if ($_.Exception -is [System.ComponentModel.Win32Exception] -or $text -match 'cancel') { $text = "No s'ha obtingut el permís d'administrador (s'ha cancel·lat el UAC?)." }
        [System.Windows.MessageBox]::Show($text, 'Impressores CPNL', 'OK', 'Warning') | Out-Null
    }
    exit
}

# L'identitat elevada pot ser la d'un administrador diferent de la persona que té l'escriptori obert.
# El SID de l'Explorer de la mateixa sessió permet llegir/escriure el seu hive HKU, no el de l'administrador.
$Usuari = $identitat.Name
$UsuariSid = $identitat.User.Value
try {
    $sessio = (Get-Process -Id $PID).SessionId
    $explorer = Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" | Where-Object { $_.SessionId -eq $sessio } | Select-Object -First 1
    if ($explorer) {
        $propietari = Invoke-CimMethod -InputObject $explorer -MethodName GetOwner
        $sidProp = Invoke-CimMethod -InputObject $explorer -MethodName GetOwnerSid
        if ($sidProp.Sid) { $UsuariSid = $sidProp.Sid; $Usuari = '{0}\{1}' -f $propietari.Domain, $propietari.User }
    }
} catch { }

# ================================================================ LÒGICA ==
# ---------------------------------------------------------------- registre --
$CarpetaRegistre = Join-Path $env:ProgramData 'CPNLImpressores'
New-Item -ItemType Directory -Force -Path $CarpetaRegistre | Out-Null
$FitxerRegistre = Join-Path $CarpetaRegistre 'registre.log'

<#
.SYNOPSIS
Afegeix una línia amb data, usuari i acció al registre de l'aplicació.
.PARAMETER Text
Missatge que descriu l'acció o incidència.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: afegeix text UTF-8 a %ProgramData%\CPNLImpressores\registre.log.
#>
function Escriure-Registre([string]$Text) {
    $linia = '{0:yyyy-MM-dd HH:mm:ss}  [{1} | admin: {2}\{3}]  {4}' -f (Get-Date), $Usuari, $env:USERDOMAIN, $env:USERNAME, $Text
    try { Add-Content -LiteralPath $FitxerRegistre -Value $linia -Encoding UTF8 } catch { }
}

# ------------------------------------------------------------ arquitectura --

$Arq = $env:PROCESSOR_ARCHITECTURE
if ($env:PROCESSOR_ARCHITEW6432) { $Arq = $env:PROCESSOR_ARCHITEW6432 }
$EntornNatiu = @{ 'AMD64' = 'Windows x64'; 'ARM64' = 'Windows ARM64'; 'x86' = 'Windows NT x86' }[$Arq]
$SeccioInf   = @{ 'AMD64' = 'NTamd64';     'ARM64' = 'NTarm64';       'x86' = 'NTx86' }[$Arq]

# ------------------------------------------- preferències d'impressió (DEVMODE) --
# Lectura i escriptura dels valors per defecte d'una impressora (PRINTER_INFO_8 / _2).
# Els offsets de dmSize (68) i dmDriverExtra (70) corresponen al DEVMODEW de Windows;
# l'extensió privada del controlador comença després de dmSize i només s'ha de tocar si coincideix
# la mida i la signatura esperades per aquesta versió del controlador Sharp.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class CpnlDevMode {
    [StructLayout(LayoutKind.Sequential)]
    struct PRINTER_DEFAULTS { public IntPtr pDatatype; public IntPtr pDevMode; public int DesiredAccess; }
    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool OpenPrinter(string name, out IntPtr h, ref PRINTER_DEFAULTS pd);
    [DllImport("winspool.drv", SetLastError = true)]
    static extern bool ClosePrinter(IntPtr h);
    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool GetPrinter(IntPtr h, int level, IntPtr buf, int cb, out int needed);
    [DllImport("winspool.drv", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool SetPrinter(IntPtr h, int level, IntPtr buf, int cmd);
    const int PRINTER_ALL_ACCESS = 0x000F000C;

    // Obre la cua local amb accés suficient per llegir i actualitzar les preferències; el caller tanca el handle.
    // Paràmetres: nom de la cua. Retorna: handle Winspool. Efectes laterals: reserva un handle del sistema.
    static IntPtr Obrir(string nom) {
        PRINTER_DEFAULTS pd = new PRINTER_DEFAULTS();
        pd.DesiredAccess = PRINTER_ALL_ACCESS;
        IntPtr h;
        if (!OpenPrinter(nom, out h, ref pd)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        return h;
    }
    // Copia el DEVMODE estàndard i l'extensió privada completa des del punter natiu.
    // Paràmetres: punter DEVMODE. Retorna: bytes gestionats o null. Efectes laterals: llegeix memòria nativa.
    static byte[] CopiarDevMode(IntPtr p) {
        if (p == IntPtr.Zero) return null;
        // DEVMODEW estàndard ocupa dmSize bytes; dmDriverExtra indica l'extensió privada del fabricant.
        int mida = Marshal.ReadInt16(p, 68) + Marshal.ReadInt16(p, 70);   // dmSize + dmDriverExtra
        byte[] b = new byte[mida];
        Marshal.Copy(p, b, 0, mida);
        return b;
    }
    // Llegeix les preferències per defecte amb PRINTER_INFO_8 i, si cal, busca-les a PRINTER_INFO_2.
    // Paràmetres: nom de la cua. Retorna: DEVMODE o null. Efectes laterals: obre/tanca la cua i reserva memòria temporal.
    public static byte[] Llegir(string nom) {
        IntPtr h = Obrir(nom);
        try {
            foreach (int nivell in new int[] { 8, 2 }) {
                int cal;
                GetPrinter(h, nivell, IntPtr.Zero, 0, out cal);
                if (cal <= 0) continue;
                IntPtr buf = Marshal.AllocHGlobal(cal);
                try {
                    if (!GetPrinter(h, nivell, buf, cal, out cal)) continue;
                    IntPtr pDev = nivell == 8 ? Marshal.ReadIntPtr(buf) : Marshal.ReadIntPtr(buf, 7 * IntPtr.Size);
                    byte[] dm = CopiarDevMode(pDev);
                    if (dm != null) return dm;
                } finally { Marshal.FreeHGlobal(buf); }
            }
            return null;
        } finally { ClosePrinter(h); }
    }
    // Escriu les preferències per defecte de la cua a partir del DEVMODE rebut.
    // Paràmetres: nom de la cua i bytes del DEVMODE. Retorna: res. Efectes laterals: modifica la configuració de la cua.
    public static void Escriure(string nom, byte[] dm) {
        IntPtr h = Obrir(nom);
        IntPtr pDev = Marshal.AllocHGlobal(dm.Length);
        IntPtr info = Marshal.AllocHGlobal(IntPtr.Size);
        try {
            Marshal.Copy(dm, 0, pDev, dm.Length);
            Marshal.WriteIntPtr(info, pDev);
            // PRINTER_INFO_8 actualitza les preferències per defecte de la cua, no les d'un document.
            if (!SetPrinter(h, 8, info, 0)) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        } finally { Marshal.FreeHGlobal(info); Marshal.FreeHGlobal(pDev); ClosePrinter(h); }
    }
}
'@

<#
.SYNOPSIS
Comprova si el DEVMODE pertany al format Sharp esperat.
.PARAMETER Dm
Bytes del DEVMODE de la impressora.
.PARAMETER R
Metadades de retenció definides per a la marca.
.OUTPUTS
System.Boolean. Cert només si mida d'extensió i signatura coincideixen.
.NOTES
Efectes laterals: cap; la validació evita escriure offsets en una estructura desconeguda.
#>
function Es-FormatConegut([byte[]]$Dm, $R) {
    if (-not $Dm -or $Dm.Length -le $R.offsetMode) { return $false }
    if ([BitConverter]::ToUInt16($Dm, 70) -ne [int]$R.dmDriverExtra) { return $false }
    $sig = [System.Text.Encoding]::ASCII.GetString($Dm, [int]$R.offsetSignatura, $R.signatura.Length)
    return ($sig -eq $R.signatura)
}

<#
.SYNOPSIS
Activa els bits de retenció al DEVMODE ja validat.
.PARAMETER Dm
Bytes del DEVMODE que es modificaran in situ.
.PARAMETER R
Offsets i valors esperats del controlador.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: modifica el byte array rebut; no desa res al sistema.
#>
function Marcar-Retencio([byte[]]$Dm, $R) {
    $Dm[[int]$R.offsetFlags] = [byte]($Dm[[int]$R.offsetFlags] -bor [int]$R.mascaraFlags)
    $Dm[[int]$R.offsetMode] = [byte][int]$R.valorMode
}

# ----------------------------------------------------------- dades GLPI ------

<#
.SYNOPSIS
Normalitza espais en blanc i valors nuls de text extern.
.PARAMETER Text
Text d'origen.
.OUTPUTS
System.String. Text retallat i amb espais consecutius reduïts.
.NOTES
Efectes laterals: cap.
#>
function Netejar([string]$Text) {
    if ($null -eq $Text) { return '' }
    return ($Text -replace '[\u00A0\s]+', ' ').Trim()
}

<#
.SYNOPSIS
Determina la marca aplicant els patrons de la configuració.
.PARAMETER Text
Fabricant, model i nom que es volen classificar.
.OUTPUTS
System.String. Clau de marca o cadena buida si no hi ha coincidència.
.NOTES
Efectes laterals: cap.
#>
function Detectar-Marca([string]$Text) {
    foreach ($m in $Config.marques) {
        foreach ($patro in $m.detectar) { if ($Text -match $patro) { return $m.clau } }
    }
    return ''
}

<#
.SYNOPSIS
Valida que un text tingui forma d'adreça IPv4 i octets dins del rang.
.PARAMETER Ip
Adreça que s'ha de validar.
.OUTPUTS
System.Boolean.
.NOTES
Efectes laterals: cap; no comprova connectivitat ni que l'adreça estigui assignada.
#>
function Es-IpValida([string]$Ip) {
    if ($Ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { return $false }
    foreach ($o in $Ip.Split('.')) { if ([int]$o -gt 255) { return $false } }
    return $true
}

<#
.SYNOPSIS
Fa una petició GET a GLPI i converteix les respostes HTTP en errors contextuals.
.PARAMETER Uri
URL completa del recurs.
.PARAMETER Headers
Capçaleres d'autenticació i contingut.
.OUTPUTS
Microsoft.PowerShell.Commands.BasicHtmlWebResponseObject. Resposta HTTP.
.NOTES
Efectes laterals: comunica amb GLPI; no registra ni retorna tokens deliberadament.
#>
function Invoke-GlpiGet([string]$Uri, [hashtable]$Headers) {
    try {
        return Invoke-WebRequest -Uri $Uri -Method Get -Headers $Headers -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
    }
    catch {
        $response = $_.Exception.Response
        if ($response) {
            $status = [int]$response.StatusCode
            $cos = ''
            try {
                $lector = New-Object System.IO.StreamReader($response.GetResponseStream())
                try { $cos = $lector.ReadToEnd() } finally { $lector.Dispose() }
            }
            catch { $cos = '(no es pot llegir el detall de la resposta)' }
            throw "GLPI ha retornat HTTP $status a '$Uri'. $cos"
        }
        throw "No es pot contactar amb el servidor GLPI '$Uri': $($_.Exception.Message)"
    }
}

<#
.SYNOPSIS
Obté el primer valor d'una llista de propietats d'un objecte GLPI, sense distingir majúscules.
.PARAMETER Object
Objecte descodificat de la resposta JSON.
.PARAMETER Names
Noms de propietat acceptats, en ordre de preferència.
.OUTPUTS
System.Object. Valor trobat o null.
.NOTES
Efectes laterals: cap.
#>
function Get-GlpiPropertyValue($Object, [string[]]$Names) {
    if ($null -eq $Object) { return $null }
    foreach ($wanted in $Names) {
        if ($Object -is [System.Collections.IDictionary]) {
            foreach ($key in $Object.Keys) {
                if ([string]::Equals([string]$key, $wanted, [System.StringComparison]::OrdinalIgnoreCase)) {
                    return $Object[$key]
                }
            }
            continue
        }
        foreach ($property in $Object.PSObject.Properties) {
            if ([string]::Equals($property.Name, $wanted, [System.StringComparison]::OrdinalIgnoreCase)) {
                return $property.Value
            }
        }
    }
    return $null
}

<#
.SYNOPSIS
Converteix valors escalares, llistes i desplegables GLPI a text visible.
.PARAMETER Value
Valor retornat per l'API.
.OUTPUTS
System.String. Valor de presentació o cadena buida.
.NOTES
Efectes laterals: cap.
#>
function Get-GlpiDisplayValue($Value) {
    if ($null -eq $Value) { return '' }
    if ($Value -is [string] -or $Value -is [System.ValueType]) { return ([string]$Value).Trim() }
    if ($Value -is [System.Collections.IEnumerable]) {
        return (@($Value | ForEach-Object { Get-GlpiDisplayValue $_ } | Where-Object { $_ }) -join ', ')
    }
    foreach ($key in @('completename', 'name', 'value', 'label', 'display_name')) {
        $nested = Get-GlpiPropertyValue $Value @($key)
        if ($null -ne $nested) { return Get-GlpiDisplayValue $nested }
    }
    return ''
}

<#
.SYNOPSIS
Obté l'ID d'una relació GLPI mitjançant HATEOAS o un camp desplegable.
.OUTPUTS
System.String. ID relacionat o cadena buida.
.NOTES
Efectes laterals: cap.
#>
function Get-GlpiRelatedId($Object, [string]$Relation, [string[]]$Properties) {
    $links = Get-GlpiPropertyValue $Object @('links')
    $pattern = '(?i)(?:^|/){0}/(\d+)(?:[/?#]|$)' -f [regex]::Escape($Relation)
    foreach ($link in @($links)) {
        if ([string](Get-GlpiPropertyValue $link @('rel')) -ieq $Relation) {
            $href = [string](Get-GlpiPropertyValue $link @('href'))
            if ($href -match $pattern) { return [string]$Matches[1] }
        }
    }

    $value = Get-GlpiPropertyValue $Object $Properties
    if ($null -eq $value) { return '' }
    if ($value -is [System.ValueType]) { return [string]$value }
    $id = Get-GlpiPropertyValue $value @('id')
    if ($null -ne $id) { return [string]$id }
    if ([string]$value -match '^\d+$') { return [string]$value }
    return ''
}

<#
.SYNOPSIS
Busca recursivament una IPv4 vàlida dins d'un valor de xarxa de GLPI.
.PARAMETER Value
Valor escalar o estructura JSON on pot aparèixer l'adreça.
.PARAMETER Depth
Profunditat recursiva actual; es limita per evitar recórrer estructures cícliques o anòmales.
.OUTPUTS
System.String. Primera IPv4 vàlida o cadena buida.
.NOTES
Efectes laterals: cap.
#>
function Get-IPv4FromNetworkValue($Value, [int]$Depth = 0) {
    if ($null -eq $Value -or $Depth -gt 8) { return '' }
    if ($Value -is [string]) {
        foreach ($match in [regex]::Matches($Value, '(?<!\d)(?:\d{1,3}\.){3}\d{1,3}(?!\d)')) {
            if (Es-IpValida $match.Value) { return $match.Value }
        }
        return ''
    }
    if ($Value -is [System.Collections.IDictionary]) {
        foreach ($key in $Value.Keys) {
            $ip = Get-IPv4FromNetworkValue $Value[$key] ($Depth + 1)
            if ($ip) { return $ip }
        }
        return ''
    }
    if ($Value -is [System.Collections.IEnumerable]) {
        foreach ($item in $Value) {
            $ip = Get-IPv4FromNetworkValue $item ($Depth + 1)
            if ($ip) { return $ip }
        }
        return ''
    }
    foreach ($property in $Value.PSObject.Properties) {
        $ip = Get-IPv4FromNetworkValue $property.Value ($Depth + 1)
        if ($ip) { return $ip }
    }
    return ''
}

<#
.SYNOPSIS
Extreu la primera adreça IPv4 de les propietats de xarxa d'una impressora GLPI.
.PARAMETER Printer
Objecte d'impressora descodificat de JSON.
.OUTPUTS
System.String. Adreça IPv4 vàlida o cadena buida.
.NOTES
Efectes laterals: cap.
#>
function Get-GlpiPrinterIP($Printer) {
    foreach ($property in $Printer.PSObject.Properties) {
        if ($property.Name -match '(?i)^(ip|ipaddress|ip_address|network_ip|xarxa)$') {
            $ip = Get-IPv4FromNetworkValue $property.Value
            if ($ip) { return $ip }
        }
    }
    foreach ($property in $Printer.PSObject.Properties) {
        if ($property.Name -match '(?i)network|xarxa|ipaddress') {
            $ip = Get-IPv4FromNetworkValue $property.Value
            if ($ip) { return $ip }
        }
    }
    return ''
}

<#
.SYNOPSIS
Retalla el prefix institucional conegut d'una ubicació.
.PARAMETER Ubicacio
Nom complet d'ubicació de GLPI.
.OUTPUTS
System.String. Nom normalitzat per comparar i mostrar.
.NOTES
Efectes laterals: cap.
#>
function Normalitzar-Ubicacio([string]$Ubicacio) {
    $ubicacioCurta = Netejar $Ubicacio
    $ubicacioCurta = $ubicacioCurta -replace '(?i)^CONSORCI PER (LA )?NORMALITZACI[OÓ] LING[UÜ][IÍ]STICA\s*[-–]\s*', ''
    return (Netejar $ubicacioCurta)
}

<#
.SYNOPSIS
Llegeix tots els registres d'impressores de GLPI amb rangs consecutius.
.PARAMETER Headers
Capçaleres d'una sessió GLPI autenticada.
.OUTPUTS
System.Collections.ArrayList. Tots els objectes d'impressora retornats.
.NOTES
Efectes laterals: fa peticions GET. Valida Content-Range, el total i la mida de cada pàgina perquè
canvis concurrentment al catàleg no provoquin una llista parcial aparentment vàlida.
#>
function Get-GlpiPrinters([hashtable]$Headers) {
    $start = 0
    $total = $null
    $result = New-Object System.Collections.ArrayList
    while ($null -eq $total -or $start -lt $total) {
        $end = $start + $GlpiPageSize - 1
        # L'API no retorna necessàriament el catàleg sencer: Content-Range és la font del total i del
        # següent offset, per això no es dedueix el final només de la quantitat d'elements de la pàgina.
        $uri = '{0}/Printer/?expand_dropdowns=true&get_hateoas=true&with_networkports=true&range={1}-{2}' -f $GlpiBaseUrl.TrimEnd('/'), $start, $end
        $response = Invoke-GlpiGet -Uri $uri -Headers $Headers
        $rangeHeader = [string]$response.Headers['Content-Range']
        if ($rangeHeader -notmatch '^\s*(\d+)-(\d+)/(\d+)\s*$') {
            throw "GLPI no ha retornat un Content-Range vàlid en consultar les impressores: '$rangeHeader'."
        }
        $rangeStart = [int]$Matches[1]
        $rangeEnd = [int]$Matches[2]
        $pageTotal = [int]$Matches[3]
        if ($null -eq $total) {
            $total = $pageTotal
            if ($total -eq 0) { throw "GLPI no ha retornat cap impressora." }
        }
        elseif ($pageTotal -ne $total) {
            throw "El total d'impressores de GLPI ha canviat durant la paginació ($total -> $pageTotal). Torna-ho a provar."
        }
        if ($rangeStart -ne $start -or $rangeEnd -lt $rangeStart) {
            throw "GLPI ha retornat un rang inesperat: '$rangeHeader' (s'esperava començar a $start)."
        }

        try {
            $page = ConvertFrom-Json -InputObject $response.Content
            if ($null -eq $page) { $page = @() }
            elseif ($page -isnot [System.Array]) { $page = @($page) }
        }
        catch { throw "La resposta de GLPI no és JSON vàlid: $($_.Exception.Message)" }
        if ($page.Count -eq 0) { throw "GLPI ha retornat una pàgina buida abans d'arribar al final ($rangeHeader)." }
        if ($page.Count -ne ($rangeEnd - $rangeStart + 1)) {
            throw "La quantitat d'impressores no coincideix amb Content-Range '$rangeHeader'."
        }
        foreach ($printer in $page) { [void]$result.Add($printer) }
        $start = $rangeEnd + 1
    }
    return , $result
}

<#
.SYNOPSIS
Llegeix tots els registres d'ubicacions de GLPI amb rangs consecutius.
.PARAMETER Headers
Capçaleres d'una sessió GLPI autenticada.
.OUTPUTS
System.Collections.ArrayList. Objectes d'ubicació amb IDs i camps propis.
.NOTES
Efectes laterals: fa peticions GET i valida Content-Range i la mida de cada pàgina.
#>
function Get-GlpiLocations([hashtable]$Headers) {
    $start = 0
    $total = $null
    $result = New-Object System.Collections.ArrayList
    while ($null -eq $total -or $start -lt $total) {
        $end = $start + $GlpiPageSize - 1
        $uri = '{0}/Location/?expand_dropdowns=false&get_hateoas=false&range={1}-{2}' -f $GlpiBaseUrl.TrimEnd('/'), $start, $end
        $response = Invoke-GlpiGet -Uri $uri -Headers $Headers
        $rangeHeader = [string]$response.Headers['Content-Range']
        if ($rangeHeader -notmatch '^\s*(\d+)-(\d+)/(\d+)\s*$') {
            throw "GLPI no ha retornat un Content-Range vàlid en consultar les ubicacions: '$rangeHeader'."
        }
        $rangeStart = [int]$Matches[1]
        $rangeEnd = [int]$Matches[2]
        $pageTotal = [int]$Matches[3]
        if ($null -eq $total) { $total = $pageTotal }
        elseif ($pageTotal -ne $total) {
            throw "El total d'ubicacions de GLPI ha canviat durant la paginació ($total -> $pageTotal). Torna-ho a provar."
        }
        if ($total -eq 0) { break }
        if ($rangeStart -ne $start -or $rangeEnd -lt $rangeStart) {
            throw "GLPI ha retornat un rang inesperat: '$rangeHeader' (s'esperava començar a $start)."
        }

        try {
            $page = ConvertFrom-Json -InputObject $response.Content
            if ($null -eq $page) { $page = @() }
            elseif ($page -isnot [System.Array]) { $page = @($page) }
        }
        catch { throw "La resposta d'ubicacions de GLPI no és JSON vàlid: $($_.Exception.Message)" }
        if ($page.Count -eq 0) { throw "GLPI ha retornat una pàgina d'ubicacions buida abans d'arribar al final ($rangeHeader)." }
        if ($page.Count -ne ($rangeEnd - $rangeStart + 1)) {
            throw "La quantitat d'ubicacions no coincideix amb Content-Range '$rangeHeader'."
        }
        foreach ($location in $page) { [void]$result.Add($location) }
        $start = $rangeEnd + 1
    }
    return , $result
}

<#
.SYNOPSIS
Ordena les ubicacions en ordre jeràrquic, amb els fills després del pare.
.PARAMETER Locations
Registres d'ubicació de GLPI.
.PARAMETER LocationsById
Ubicacions indexades per ID.
.OUTPUTS
System.Collections.ArrayList. Ubicacions ordenades en recorregut de preordre.
.NOTES
Efectes laterals: cap.
#>
function Sort-GlpiLocations($Locations, [hashtable]$LocationsById) {
    $childrenByParent = @{}
    $roots = New-Object System.Collections.ArrayList
    foreach ($location in $Locations) {
        $parentId = [string](Get-GlpiPropertyValue $location @('locations_id'))
        if (-not $parentId -or $parentId -eq '0' -or -not $LocationsById.ContainsKey($parentId)) {
            [void]$roots.Add($location)
            continue
        }
        if (-not $childrenByParent.ContainsKey($parentId)) {
            $childrenByParent[$parentId] = New-Object System.Collections.ArrayList
        }
        [void]$childrenByParent[$parentId].Add($location)
    }

    $roots = @($roots | Sort-Object { [int](Get-GlpiPropertyValue $_ @('level')) }, { [string](Get-GlpiPropertyValue $_ @('name')) })
    $stack = New-Object System.Collections.Stack
    for ($i = $roots.Count - 1; $i -ge 0; $i--) { $stack.Push($roots[$i]) }
    $visited = @{}
    $result = New-Object System.Collections.ArrayList
    while ($stack.Count -gt 0) {
        $location = $stack.Pop()
        $id = [string](Get-GlpiPropertyValue $location @('id'))
        if (-not $id -or $visited.ContainsKey($id)) { continue }
        $visited[$id] = $true
        [void]$result.Add($location)
        if ($childrenByParent.ContainsKey($id)) {
            $children = @($childrenByParent[$id] | Sort-Object { [int](Get-GlpiPropertyValue $_ @('level')) }, { [string](Get-GlpiPropertyValue $_ @('name')) })
            for ($i = $children.Count - 1; $i -ge 0; $i--) { $stack.Push($children[$i]) }
        }
    }
    $remaining = @($Locations | Where-Object { -not $visited.ContainsKey([string](Get-GlpiPropertyValue $_ @('id'))) } |
        Sort-Object { [int](Get-GlpiPropertyValue $_ @('level')) }, { [string](Get-GlpiPropertyValue $_ @('name')) })
    foreach ($location in $remaining) { [void]$result.Add($location) }
    return , $result
}

<#
.SYNOPSIS
Autentica a GLPI, consulta les dades de l'usuari i transforma impressores en files instal·lables.
.OUTPUTS
System.Collections.ArrayList. Impressores normalitzades amb detalls d'ubicació, marca, IP i nom local.
.NOTES
Efectes laterals: inicia i tanca una sessió API, llegeix User, Location i Printer i registra incidències.
El comentari de User és la font del codi Sharp; la ubicació de User s'utilitza per recomanar impressores.
#>
function Carregar-Impressores {
    $script:CodiGlpi = ''
    $script:UbicacioGlpi = ''
    $script:IdUbicacioGlpi = ''
    $script:UbicacionsGlpi = New-Object System.Collections.ArrayList
    $script:UsuariGlpiTrobat = $false
    $script:ConsultaUsuariGlpiFallida = $false
    if ([string]::IsNullOrWhiteSpace($GlpiBaseUrl)) { throw "Configura l'URL de l'API GLPI a 'glpi.baseUrl' o a GLPI_BASE_URL." }
    if ([string]::IsNullOrWhiteSpace($GlpiUserToken)) { throw "Falta el user_token de GLPI. Configura 'glpi.userToken' o GLPI_USER_TOKEN." }
    $uriBase = $null
    if (-not [System.Uri]::TryCreate($GlpiBaseUrl, [System.UriKind]::Absolute, [ref]$uriBase) -or $uriBase.Scheme -notin @('http', 'https')) {
        throw "L'URL GLPI no és vàlida: '$GlpiBaseUrl'."
    }

    $headers = @{
        'Content-Type' = 'application/json'
        'Authorization' = "user_token $GlpiUserToken"
        'X-GLPI-Sanitized-Content' = 'false'
    }
    if (-not [string]::IsNullOrWhiteSpace($GlpiAppToken)) { $headers['App-Token'] = $GlpiAppToken }
    $tokenSessio = ''
    $fallada = $null
    $llista = New-Object System.Collections.ArrayList
    try {
        $urlInit = '{0}/initSession' -f $GlpiBaseUrl.TrimEnd('/')
        try {
            $initResponse = Invoke-GlpiGet -Uri $urlInit -Headers $headers
            $init = ConvertFrom-Json -InputObject $initResponse.Content
            $tokenSessio = [string]$init.session_token
            if ([string]::IsNullOrWhiteSpace($tokenSessio)) { throw "GLPI no ha retornat session_token." }
        }
        catch {
            if ($_.Exception.Message -like 'No es pot contactar amb el servidor GLPI*') { throw }
            throw "No s'ha pogut autenticar amb GLPI. Comprova el user_token, l'App-Token i els permisos de l'usuari sistemes.api. $($_.Exception.Message)"
        }

        # Després d'initSession, GLPI exigeix el Session-Token a les consultes; killSession el rep
        # també al bloc finally perquè la sessió temporal no quedi oberta si una lectura falla.
        $headers['Session-Token'] = $tokenSessio
        $locations = Get-GlpiLocations -Headers $headers
        $locationsById = @{}
        foreach ($location in $locations) {
            $locationId = [string](Get-GlpiPropertyValue $location @('id'))
            if (-not $locationId) { throw "GLPI ha retornat una ubicació sense ID." }
            if ($locationsById.ContainsKey($locationId)) { throw "GLPI ha retornat l'ID d'ubicació duplicat '$locationId'." }
            $locationsById[$locationId] = $location
        }
        $script:UbicacionsGlpi = Sort-GlpiLocations -Locations $locations -LocationsById $locationsById
        try {
            $login = $Usuari.Split('\')[-1]
            if ([string]::IsNullOrWhiteSpace($login)) { throw "No s'ha pogut determinar el nom d'usuari per consultar GLPI." }
            $loginCodificat = [System.Uri]::EscapeDataString($login)
            # La ubicació i el comentari són dades de l'usuari connectat, no de l'administrador elevat;
            # per això es cerca el login de l'Explorer recuperat abans de consultar les impressores.
            $uriUsuari = '{0}/User/?searchText[name]={1}' -f $GlpiBaseUrl.TrimEnd('/'), $loginCodificat
            while ($true) {
                $response = Invoke-GlpiGet -Uri $uriUsuari -Headers $headers
                $usuaris = ConvertFrom-Json -InputObject $response.Content
                if ($null -eq $usuaris) { $usuaris = @() }
                elseif ($usuaris -isnot [System.Array]) { $usuaris = @($usuaris) }
                $usuariGlpi = $usuaris | Where-Object { ([string](Get-GlpiPropertyValue $_ @('name'))) -eq $login } | Select-Object -First 1
                if ($usuariGlpi) {
                    $script:UsuariGlpiTrobat = $true
                    $idUsuari = [string](Get-GlpiPropertyValue $usuariGlpi @('id'))
                    if ([string]::IsNullOrWhiteSpace($idUsuari)) { throw "GLPI no ha retornat l'ID de l'usuari '$login'." }
                    $uriDetallUsuari = '{0}/User/{1}?expand_dropdowns=true' -f $GlpiBaseUrl.TrimEnd('/'), [System.Uri]::EscapeDataString($idUsuari)
                    $responseDetallUsuari = Invoke-GlpiGet -Uri $uriDetallUsuari -Headers $headers
                    $detallUsuari = ConvertFrom-Json -InputObject $responseDetallUsuari.Content
                    $script:CodiGlpi = ([string](Get-GlpiPropertyValue $detallUsuari @('comment'))).Trim()
                    $script:IdUbicacioGlpi = Get-GlpiRelatedId $detallUsuari 'Location' @('locations_id', 'location', 'Ubicació', 'ubicacio')
                    if ($script:IdUbicacioGlpi -and $locationsById.ContainsKey($script:IdUbicacioGlpi)) {
                        $script:UbicacioGlpi = [string](Get-GlpiPropertyValue $locationsById[$script:IdUbicacioGlpi] @('name'))
                    }
                    else {
                        $ubicacioUsuari = Get-GlpiDisplayValue (Get-GlpiPropertyValue $detallUsuari @('locations_id', 'location', 'Ubicació', 'ubicacio'))
                        if ($ubicacioUsuari -match '\s*>\s*') { $ubicacioUsuari = ($ubicacioUsuari -split '\s*>\s*')[-1] }
                        $script:UbicacioGlpi = Normalitzar-Ubicacio $ubicacioUsuari
                        if ($script:UbicacioGlpi -eq '0') { $script:UbicacioGlpi = '' }
                    }
                    break
                }

                $rangeHeader = [string]$response.Headers['Content-Range']
                if ($rangeHeader -notmatch '^\s*(\d+)-(\d+)/(\d+)\s*$') { break }
                $rangeEnd = [int]$Matches[2]
                $totalUsuaris = [int]$Matches[3]
                $inici = $rangeEnd + 1
                if ($inici -ge $totalUsuaris) { break }
                $final = [Math]::Min($inici + $GlpiPageSize - 1, $totalUsuaris - 1)
                $uriUsuari = '{0}/User/?searchText[name]={1}&range={2}-{3}' -f $GlpiBaseUrl.TrimEnd('/'), $loginCodificat, $inici, $final
            }
        }
        catch {
            $script:ConsultaUsuariGlpiFallida = $true
            Escriure-Registre ("AVÍS: no s'han pogut consultar les dades de l'usuari a GLPI: {0}" -f $_.Exception.Message)
        }
        $printers = Get-GlpiPrinters -Headers $headers
        for ($i = 0; $i -lt $printers.Count; $i++) {
            $printer = $printers[$i]
            $printerId = Get-GlpiDisplayValue (Get-GlpiPropertyValue $printer @('id'))
            $locationId = Get-GlpiRelatedId $printer 'Location' @('locations_id', 'location', 'Ubicació', 'ubicacio')
            $locationRecord = $null
            if ($locationId -and $locationId -ne '0') {
                if (-not $locationsById.ContainsKey($locationId)) {
                    throw "La impressora GLPI '$printerId' referencia la ubicació '$locationId', però GLPI no l'ha retornada."
                }
                $locationRecord = $locationsById[$locationId]
            }
            else {
                $locationValue = Get-GlpiDisplayValue (Get-GlpiPropertyValue $printer @('locations_id', 'location', 'Ubicació', 'ubicacio'))
                if ($locationValue -and $locationValue -ne '0') {
                    throw "No s'ha pogut obtenir l'ID de la ubicació de la impressora GLPI '$printerId'."
                }
            }
            $location = if ($locationRecord) { Netejar ([string](Get-GlpiPropertyValue $locationRecord @('name'))) } else { '' }
            $locationShort = $location
            $town = if ($locationRecord) { Netejar ([string](Get-GlpiPropertyValue $locationRecord @('town'))) } else { '' }
            $address = if ($locationRecord) { Netejar ([string](Get-GlpiPropertyValue $locationRecord @('address'))) } else { '' }
            $building = if ($locationRecord) { Netejar ([string](Get-GlpiPropertyValue $locationRecord @('building'))) } else { '' }
            $room = if ($locationRecord) { Netejar ([string](Get-GlpiPropertyValue $locationRecord @('room'))) } else { '' }
            $manufacturer = Netejar (Get-GlpiDisplayValue (Get-GlpiPropertyValue $printer @('manufacturer_id', 'manufacturers_id', 'manufacturer', 'Fabricant')))
            $modelOriginal = Netejar (Get-GlpiDisplayValue (Get-GlpiPropertyValue $printer @('printermodels_id', 'printermodel_id', 'models_id', 'model', 'Model')))
            $name = Netejar (Get-GlpiDisplayValue (Get-GlpiPropertyValue $printer @('name', 'Nom')))
            $serial = Netejar (Get-GlpiDisplayValue (Get-GlpiPropertyValue $printer @('serial', 'Serial')))
            $notes = Netejar (Get-GlpiDisplayValue (Get-GlpiPropertyValue $printer @('comments', 'comment', 'notes')))
            $ip = Get-GlpiPrinterIP $printer

            $model = $modelOriginal
            foreach ($invalid in $Config.modelsNoValids) {
                if ($model -and $model.StartsWith($invalid, [System.StringComparison]::OrdinalIgnoreCase)) { $model = ''; break }
            }
            $label = $name -replace '([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}', ''
            $label = $label -replace '(?i)\bno canviar\b', '' -replace '^/\d+\s*', ''
            $label = Netejar $label
            if (-not $label) { $label = $model }
            $ipOk = Es-IpValida $ip
            if (-not $label) { $label = ('Impressora ' + $(if ($ipOk) { $ip } else { '' })).Trim() }

            $brand = Detectar-Marca ("{0} {1} {2}" -f $manufacturer, $modelOriginal, $name)
            $brandName = if ($brand) { $brand } else { $manufacturer }
            $nameParts = @($brandName, $model, $locationShort) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
            $windowsName = $nameParts -join ' '
            if ($notes) { $windowsName += " - $notes" }
            $windowsName = Netejar ($windowsName -replace '[\\,!]', ' ')
            if ($windowsName.Length -gt 120) { $windowsName = $windowsName.Substring(0, 120).Trim() }
            [void]$llista.Add(@{
                id            = $(if ($printerId) { 'G' + $printerId } else { 'G' + ($i + 1) })
                codi          = ''
                idUbicacio    = $locationId
                oficina       = $location
                oficinaCurta  = $locationShort
                town          = $town
                address       = $address
                building      = $building
                room          = $room
                fabricant     = $manufacturer
                ip            = $(if ($ipOk) { $ip } else { '' })
                model         = $model
                modelOriginal = $modelOriginal
                nomGlpi       = $name
                serial        = $serial
                notes         = $notes
                etiqueta      = $label
                nomImpressora = $windowsName
                marca         = $brand
                marcaNom      = $brandName
                avis          = $(if (-not $ipOk) { 'Sense IP' } else { '' })
                instalable    = $ipOk
            })
        }
    }
    catch { $fallada = $_.Exception; throw }
    finally {
        if ($tokenSessio) {
            try {
                $urlKill = '{0}/killSession' -f $GlpiBaseUrl.TrimEnd('/')
                [void](Invoke-GlpiGet -Uri $urlKill -Headers $headers)
            }
            catch {
                if ($fallada) { Escriure-Registre ("ERROR tancant la sessió GLPI: {0}" -f $_.Exception.Message) }
                else { throw "No s'ha pogut tancar la sessió GLPI correctament: $($_.Exception.Message)" }
            }
        }
    }

    # Sense comentari, els mateixos models a la mateixa ubicació es numeren.
    $grupsSenseComentari = $llista |
        Where-Object { -not $_.notes } |
        Group-Object { @($_.marcaNom, $_.model, $_.oficinaCurta) -join [char]31 } |
        Where-Object { $_.Count -gt 1 }
    foreach ($g in $grupsSenseComentari) {
        for ($i = 0; $i -lt $g.Count; $i++) {
            $g.Group[$i].nomImpressora = '{0} {1}' -f $g.Group[$i].nomImpressora, ($i + 1)
        }
    }

    # Qualsevol col·lisió restant rep la IP perquè els noms de Windows siguin únics.
    $grups = $llista | Group-Object { $_.nomImpressora } | Where-Object { $_.Count -gt 1 }
    foreach ($g in $grups) {
        foreach ($e in $g.Group) { if ($e.ip) { $e.nomImpressora = "{0} ({1})" -f $e.nomImpressora, $e.ip } }
    }
    if (-not $script:UbicacioGlpi) {
        Escriure-Registre "No s'ha trobat cap ubicació per a l'usuari a GLPI; no es recomanaran impressores."
    }
    else {
        $coincidencies = @($llista | Where-Object {
            $_.instalable -and $(if ($script:IdUbicacioGlpi) { $_.idUbicacio -eq $script:IdUbicacioGlpi } else { $_.oficinaCurta -ieq $script:UbicacioGlpi })
        }).Count
        if ($coincidencies -eq 0) {
            Escriure-Registre ("No hi ha impressores instal·lables a la ubicació de l'usuari '{0}'; no es recomanaran impressores." -f $script:UbicacioGlpi)
        }
    }
    return , $llista
}

# --------------------------------------------------------- estat de l'equip --
<#
.SYNOPSIS
Comprova si el nom correspon a una impressora protegida del sistema.
.PARAMETER Nom
Nom local de la impressora.
.OUTPUTS
System.Boolean.
.NOTES
Efectes laterals: cap; els patrons es llegeixen de impressoresDeSistema.
#>
function Es-DeSistema([string]$Nom) {
    foreach ($p in $Config.impressoresDeSistema) { if ($Nom -like $p) { return $true } }
    return $false
}

<#
.SYNOPSIS
Construeix una llista de les impressores i ports actuals de Windows.
.OUTPUTS
System.Collections.ArrayList. Impressores locals amb port, IP i possible model GLPI.
.NOTES
Paràmetres: cap. Efectes laterals: consulta PrintManagement; no modifica la cua d'impressió.
#>
function Obtenir-Installades {
    $ports = @{}
    foreach ($p in @(Get-PrinterPort -ErrorAction SilentlyContinue)) { $ports[$p.Name] = [string]$p.PrinterHostAddress }

    $llista = New-Object System.Collections.ArrayList
    foreach ($pr in @(Get-Printer -ErrorAction SilentlyContinue | Sort-Object Name)) {
        $ip = ''
        if ($ports.ContainsKey($pr.PortName)) { $ip = $ports[$pr.PortName] }
        $fila = $null
        if ($ip) { $fila = $script:Impressores | Where-Object { $_.ip -eq $ip } | Select-Object -First 1 }
        $seu = ''
        $idFila = ''
        $esperat = ''
        if ($fila) {
            $seu = $fila.oficinaCurta; $idFila = $fila.id
            $patro = Patro-Model $fila (Marca-DeFila $fila)
            if ($patro -and $pr.DriverName -ne $patro) { $esperat = $patro }
        }
        [void]$llista.Add(@{
            nom         = $pr.Name
            controlador = $pr.DriverName
            port        = $pr.PortName
            ip          = $ip
            sistema     = (Es-DeSistema $pr.Name)
            seu         = $seu
            idFila      = $idFila
            esperat     = $esperat
        })
    }
    return , $llista
}

# ------------------------------------------------------------ controladors --
<#
.SYNOPSIS
Cerca un controlador ja registrat a Windows per marca i patrons de nom.
.PARAMETER Marca
Configuració de marca amb patrons per defecte.
.PARAMETER Patrons
Patrons alternatius; si s'ometen, s'usen els de la marca.
.OUTPUTS
System.String. Nom del primer controlador coincident o null.
.NOTES
Efectes laterals: consulta PrintManagement i limita els resultats a l'arquitectura nativa quan es coneix.
#>
function Trobar-ControladorInstallat($Marca, $Patrons = $null) {
    if (-not $Patrons) { $Patrons = @($Marca.controladors) }
    $drivers = @(Get-PrinterDriver -ErrorAction SilentlyContinue)
    if ($EntornNatiu) { $drivers = @($drivers | Where-Object { $_.PrinterEnvironment -eq $EntornNatiu }) }
    foreach ($patro in $Patrons) {
        $d = $drivers | Where-Object { $_.Name -like $patro } | Select-Object -First 1
        if ($d) { return $d.Name }
    }
    return $null
}

<#
.SYNOPSIS
Llegeix un INF i resol els noms de controlador declarats a les seccions Models/Strings.
.PARAMETER Ruta
Camí del fitxer INF.
.OUTPUTS
System.Collections.Hashtable. Text original i noms de controlador únics.
.NOTES
Efectes laterals: llegeix el fitxer; PowerShell detecta BOM per interpretar INF habitualment UTF-16.
#>
function Llegir-NomsInf([string]$Ruta) {
    # Get-Content detecta el BOM (molts INF són UTF-16).
    $text = Get-Content -LiteralPath $Ruta -Raw -ErrorAction Stop
    $cadenes = @{}
    $models = New-Object System.Collections.ArrayList
    $seccio = ''
    foreach ($linia in ($text -split "`r?`n")) {
        $l = ($linia -replace ';.*$', '').Trim()
        if (-not $l) { continue }
        if ($l -match '^\[(.+)\]$') { $seccio = $Matches[1].Trim().ToLower(); continue }
        if ($seccio -like 'strings*') {
            if ($l -match '^([^=]+?)\s*=\s*"?(.*?)"?\s*$') {
                $clau = $Matches[1].Trim().ToLower()
                if ($seccio -eq 'strings' -or -not $cadenes.ContainsKey($clau)) { $cadenes[$clau] = $Matches[2] }
            }
            continue
        }
        if ($l -match '^"([^"]+)"\s*=') { [void]$models.Add($Matches[1]) }
        elseif ($l -match '^%([^%]+)%\s*=') { [void]$models.Add('%' + $Matches[1] + '%') }
    }
    $noms = foreach ($m in $models) {
        if ($m -match '^%(.+)%$') {
            $k = $Matches[1].ToLower()
            if ($cadenes.ContainsKey($k)) { $cadenes[$k] }
        } else { $m }
    }
    return @{ Text = $text; Noms = @($noms | Select-Object -Unique) }
}

<#
.SYNOPSIS
Busca recursivament el millor INF compatible amb els patrons de controlador.
.PARAMETER Marca
Configuració de la marca i carpeta corresponent.
.PARAMETER Patrons
Patrons de noms a cercar; per defecte s'usen els genèrics de la marca.
.OUTPUTS
System.Collections.Hashtable. Camí INF, nom coincident i prioritat; null si no n'hi ha.
.NOTES
Efectes laterals: llegeix fitxers INF i registra els que no es poden processar.
#>
function Buscar-Paquet($Marca, $Patrons = $null) {
    if (-not $Patrons) { $Patrons = @($Marca.controladors) }
    $carpeta = Join-Path $Controladors $Marca.clau
    if (-not (Test-Path -LiteralPath $carpeta)) { return $null }
    $candidats = New-Object System.Collections.ArrayList
    foreach ($inf in @(Get-ChildItem -LiteralPath $carpeta -Recurse -Filter *.inf -File -ErrorAction SilentlyContinue)) {
        try { $r = Llegir-NomsInf $inf.FullName }
        catch { Escriure-Registre ("AVÍS: no es pot llegir {0}: {1}" -f $inf.FullName, $_.Exception.Message); continue }
        if ($SeccioInf -and $r.Text -notmatch [regex]::Escape($SeccioInf)) { continue }
        for ($p = 0; $p -lt $Patrons.Count; $p++) {
            $patro = $Patrons[$p]
            $nom = $r.Noms | Where-Object { $_ -like $patro } | Select-Object -First 1
            if ($nom) { [void]$candidats.Add(@{ Inf = $inf.FullName; Nom = $nom; Prioritat = $p }); break }
        }
    }
    if ($candidats.Count -eq 0) { return $null }
    return ($candidats | Sort-Object { $_.Prioritat } | Select-Object -First 1)
}

$script:CachePaquets = @{}

<#
.SYNOPSIS
Calcula l'estat dels controladors instal·lats o dels paquets disponibles.
.PARAMETER Refresca
Si és cert, invalida la memòria cau de paquets abans de cercar.
.OUTPUTS
System.Collections.ArrayList. Estat resumit per a cada marca configurada.
.NOTES
Efectes laterals: consulta Windows i el disc; actualitza la memòria cau de paquets.
#>
function Estat-Controladors([bool]$Refresca) {
    if ($Refresca) { $script:CachePaquets = @{} }
    $res = New-Object System.Collections.ArrayList
    foreach ($m in $Config.marques) {
        $installat = Trobar-ControladorInstallat $m
        $paquet = ''
        if (-not $installat) {
            if (-not $script:CachePaquets.ContainsKey($m.clau)) { $script:CachePaquets[$m.clau] = Buscar-Paquet $m }
            $trobat = $script:CachePaquets[$m.clau]
            if ($trobat) {
                $ruta = $trobat.Inf
                if ($ruta.StartsWith($Controladors, [System.StringComparison]::OrdinalIgnoreCase)) { $ruta = $ruta.Substring($Controladors.Length).TrimStart('\') }
                $paquet = '{0}  ({1})' -f $trobat.Nom, $ruta
            }
        }
        $usos = @($script:Impressores | Where-Object { $_.marca -eq $m.clau -and $_.instalable }).Count
        [void]$res.Add(@{
            clau       = $m.clau
            nom        = $m.nom
            nota       = $m.nota
            descarrega = $m.descarrega
            installat  = [string]$installat
            paquet     = $paquet
            carpeta    = (Join-Path $Controladors $m.clau)
            usos       = $usos
        })
    }
    return , $res
}

<#
.SYNOPSIS
Assegura que hi hagi un controlador de model o genèric disponible i instal·lat.
.PARAMETER Marca
Configuració de la marca que cal instal·lar.
.PARAMETER PatroModel
Nom/patró de controlador específic del model, si n'hi ha.
.OUTPUTS
System.String. Nom del controlador llest per associar a la impressora.
.NOTES
Efectes laterals: pot registrar el controlador al magatzem amb pnputil i PrintManagement.
#>
function Assegurar-Controlador($Marca, [string]$PatroModel) {
    # Ordre: controlador del model (a l'equip, al paquet) i després el genèric (a l'equip, al paquet).
    $paquet = $null
    if ($PatroModel) {
        $installat = Trobar-ControladorInstallat $Marca @($PatroModel)
        if ($installat) { Escriure-Registre "Controlador del model ja instal·lat: $installat"; return $installat }
        # Si el paquet ja és al magatzem de controladors de Windows (d'una instal·lació anterior),
        # el controlador del model s'hi pot afegir directament, sense tornar a llegir la carpeta.
        if ($PatroModel -notmatch '[\*\?\[]') {
            try {
                Add-PrinterDriver -Name $PatroModel -ErrorAction Stop | Out-Null
                Escriure-Registre "Controlador del model afegit des del magatzem de Windows: $PatroModel"
                return $PatroModel
            } catch { }
        }
        $paquet = Buscar-Paquet $Marca @($PatroModel)
        if (-not $paquet) { Escriure-Registre "AVÍS: no trobo '$PatroModel' a $(Join-Path $Controladors $Marca.clau); es fa servir el genèric." }
    }
    if (-not $paquet) {
        $installat = Trobar-ControladorInstallat $Marca
        if ($installat) { Escriure-Registre "Controlador genèric ja instal·lat: $installat"; return $installat }
        $paquet = Buscar-Paquet $Marca
    }
    if (-not $paquet) {
        throw ("Falta el controlador de {0} ({1}). Descarrega'l i descomprimeix-lo a drivers\{2}." -f $Marca.nom, $Marca.nota, $Marca.clau)
    }
    Escriure-Registre ("Instal·lant controlador '{0}' des de {1}" -f $paquet.Nom, $paquet.Inf)

    # pnputil registra el paquet signat al Driver Store; PrintManagement crea després el controlador
    # d'impressora amb el nom resolt de l'INF per poder-lo associar a la cua.
    $sortida = & "$env:SystemRoot\System32\pnputil.exe" /add-driver "$($paquet.Inf)" /install 2>&1 | Out-String
    $codi = $LASTEXITCODE
    if (@(0, 259, 3010) -notcontains $codi) { throw ("pnputil ha fallat (codi {0}): {1}" -f $codi, $sortida.Trim()) }

    try { Add-PrinterDriver -Name $paquet.Nom -ErrorAction Stop | Out-Null }
    catch { Add-PrinterDriver -Name $paquet.Nom -InfPath $paquet.Inf -ErrorAction Stop | Out-Null }

    $script:CachePaquets = @{}
    return $paquet.Nom
}

<#
.SYNOPSIS
Construeix el nom de controlador propi d'un model a partir de la fila GLPI.
.PARAMETER Fila
Dades normalitzades de la impressora.
.PARAMETER Marca
Configuració de marca amb patró i plantilla de controlador.
.OUTPUTS
System.String. Nom del controlador o cadena buida si no es pot derivar.
.NOTES
Efectes laterals: cap.
#>
function Patro-Model($Fila, $Marca) {
    # Marques amb un paquet per família (Sharp BP): nom exacte del controlador del model.
    if (-not ($Marca -and $Marca.patroModel -and $Marca.controladorPerModel)) { return '' }
    $trobat = [regex]::Match(("{0} {1}" -f $Fila.modelOriginal, $Fila.nomGlpi), $Marca.patroModel, 'IgnoreCase')
    if (-not $trobat.Success) { return '' }
    return $Marca.controladorPerModel.Replace('{model}', $trobat.Value.ToUpper())
}

<#
.SYNOPSIS
Recupera la configuració de marca associada a una fila GLPI.
.PARAMETER Fila
Dades normalitzades de la impressora.
.OUTPUTS
System.Management.Automation.PSCustomObject. Configuració de marca o null.
.NOTES
Efectes laterals: cap.
#>
function Marca-DeFila($Fila) {
    return ($Config.marques | Where-Object { $_.clau -eq $Fila.marca } | Select-Object -First 1)
}

# ------------------------------------------------- retenció i codi (Sharp) --
<#
.SYNOPSIS
Retorna la col·lecció del registre que permet accedir al hive de l'usuari objectiu.
.OUTPUTS
Microsoft.Win32.RegistryKey. Arrel HKEY_USERS.
.NOTES
Paràmetres: cap. Efectes laterals: valida que s'hagi determinat el SID de l'usuari interactiu.
#>
function Clau-Usuari {
    if (-not $UsuariSid) { throw "No sé quin és l'usuari (falta el SID)." }
    return [Microsoft.Win32.Registry]::Users
}

<#
.SYNOPSIS
Llegeix el codi Sharp desat al perfil de l'usuari interactiu.
.OUTPUTS
System.String. Codi desat o cadena buida si no és disponible.
.NOTES
Paràmetres: cap. Efectes laterals: obre el registre de l'usuari en mode lectura; no modifica dades.
#>
function Llegir-CodiDesat {
    try {
        $k = (Clau-Usuari).OpenSubKey("$UsuariSid\Software\CPNLImpressores")
        if ($k) { try { return [string]$k.GetValue('CodiSharp', '') } finally { $k.Close() } }
    } catch { }
    return ''
}

<#
.SYNOPSIS
Desa el codi Sharp al perfil de l'usuari interactiu.
.PARAMETER Codi
Codi d'usuari introduït o obtingut de GLPI.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: escriu un valor String a HKU\<SID>\Software\CPNLImpressores.
#>
function Desar-Codi([string]$Codi) {
    # L'aplicació s'executa elevada, però el codi és una preferència de la persona connectada:
    # HKCU apuntaria al compte administrador i per això s'adreça el hive HKU amb el SID de l'Explorer.
    $k = (Clau-Usuari).CreateSubKey("$UsuariSid\Software\CPNLImpressores")
    try { $k.SetValue('CodiSharp', $Codi, [Microsoft.Win32.RegistryValueKind]::String) } finally { $k.Close() }
}

<#
.SYNOPSIS
Aplica les preferències de retenció i el codi d'usuari a una impressora Sharp.
.PARAMETER NomImpressora
Nom local exacte de la impressora.
.PARAMETER Marca
Configuració de marca que conté metadades DEVMODE de retenció.
.PARAMETER Codi
Codi que Sharp utilitzarà com a nom d'usuari, si no és buit.
.OUTPUTS
System.String. Resum de canvis efectuats o avisos.
.NOTES
Efectes laterals: modifica les preferències DEVMODE compatibles i escriu valors al hive de l'usuari.
Els offsets de l'extensió són específics del controlador i es protegeixen amb comprovació de mida/signatura.
#>
function Configurar-Sharp([string]$NomImpressora, $Marca, [string]$Codi) {
    # Retorna un text curt amb el que s'ha fet (o els avisos).
    $R = $Marca.retencio
    if (-not $R) { return '' }
    $fet = New-Object System.Collections.ArrayList

    # 1) Valors per defecte de la impressora: "Només retenir" + "Nom d'usuari" activat.
    try {
        $dm = [CpnlDevMode]::Llegir($NomImpressora)
        if (Es-FormatConegut $dm $R) {
            Marcar-Retencio $dm $R
            [CpnlDevMode]::Escriure($NomImpressora, $dm)
            [void]$fet.Add('retenció per defecte')
        } else {
            Escriure-Registre "AVÍS: format de preferències desconegut a '$NomImpressora'; no es toca la retenció."
            [void]$fet.Add('retenció NO configurada (format desconegut)')
        }
    } catch {
        Escriure-Registre ("AVÍS retenció '{0}': {1}" -f $NomImpressora, $_.Exception.Message)
        [void]$fet.Add('retenció NO configurada')
    }

    # 2) Preferències pròpies de l'usuari, si ja en té (si no, s'apliquen les de la impressora).
    if ($UsuariSid) {
        foreach ($sub in @('Printers\DevModePerUser', 'Printers\DevModes2')) {
            try {
                $k = (Clau-Usuari).OpenSubKey("$UsuariSid\$sub", $true)
                if (-not $k) { continue }
                try {
                    $v = $k.GetValue($NomImpressora)
                    if ($v -is [byte[]] -and (Es-FormatConegut $v $R)) {
                        Marcar-Retencio $v $R
                        $k.SetValue($NomImpressora, $v, [Microsoft.Win32.RegistryValueKind]::Binary)
                    }
                } finally { $k.Close() }
            } catch { }
        }
    }

    # 3) Sharp consulta aquest valor al perfil del propietari de la sessió; HKU\<SID> evita escriure
    # al perfil de l'administrador que ha acceptat UAC en lloc del perfil de la persona que imprimirà.
    if ($Codi) {
        $k = (Clau-Usuari).CreateSubKey("$UsuariSid\Software\SHARP\$NomImpressora\printer_ui\job_control")
        try {
            $k.SetValue('set_login_name', 1, [Microsoft.Win32.RegistryValueKind]::DWord)
            $k.SetValue('login_name', $Codi, [Microsoft.Win32.RegistryValueKind]::String)
        } finally { $k.Close() }
        [void]$fet.Add('codi d''usuari')
    }
    Escriure-Registre ("Sharp '{0}': {1}" -f $NomImpressora, ($fet -join ', '))
    return ($fet -join ', ')
}

<#
.SYNOPSIS
Aplica un codi a totes les cues instal·lades que fan servir controladors Sharp.
.PARAMETER Codi
Codi d'usuari que s'ha de propagar.
.OUTPUTS
System.Int32. Nombre d'impressores configurades.
.NOTES
Efectes laterals: modifica el registre i preferències de les cues Sharp locals.
#>
function Configurar-TotesSharp([string]$Codi) {
    $n = 0
    foreach ($pr in @(Get-Printer -ErrorAction SilentlyContinue)) {
        $marca = $Config.marques | Where-Object { $_.retencio -and $pr.DriverName -like ($_.clau + '*') } | Select-Object -First 1
        if (-not $marca) { continue }
        [void](Configurar-Sharp $pr.Name $marca $Codi)
        $n++
    }
    return $n
}

# ---------------------------------------------------------------- accions --
<#
.SYNOPSIS
Instal·la una impressora GLPI com a cua Standard TCP/IP local.
.PARAMETER Id
Identificador intern de la fila GLPI.
.PARAMETER ClauMarca
Clau de marca seleccionada o detectada.
.OUTPUTS
System.String. Resultat de la instal·lació o avís que ja existia.
.NOTES
Efectes laterals: pot instal·lar un controlador, crear port/cua i configurar Sharp.
#>
function Installar-Impressora([string]$Id, [string]$ClauMarca) {
    $fila = $script:PerId[$Id]
    if (-not $fila) { throw "Aquesta impressora no és a la llista." }
    if (-not $fila.instalable) { throw "No té una IP vàlida a GLPI." }

    if (-not $ClauMarca) { $ClauMarca = $fila.marca }
    $marca = $Config.marques | Where-Object { $_.clau -eq $ClauMarca } | Select-Object -First 1
    if (-not $marca) { throw "Cal triar la marca." }

    $nom = $fila.nomImpressora
    $existents = @(Get-Printer -ErrorAction SilentlyContinue)
    if ($existents | Where-Object { $_.Name -eq $nom }) { return "Ja hi era." }

    $portsIp = @(Get-PrinterPort -ErrorAction SilentlyContinue | Where-Object { [string]$_.PrinterHostAddress -eq $fila.ip } | ForEach-Object { $_.Name })
    $mateixaIp = $existents | Where-Object { $portsIp -contains $_.PortName } | Select-Object -First 1
    if ($mateixaIp) { return ("Ja hi és amb el nom '{0}'." -f $mateixaIp.Name) }

    $controlador = Assegurar-Controlador $marca (Patro-Model $fila $marca)

    $nomPort = $Config.prefixPort + $fila.ip
    if (-not (Get-PrinterPort -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $nomPort })) {
        Add-PrinterPort -Name $nomPort -PrinterHostAddress $fila.ip -ErrorAction Stop | Out-Null
    }
    Add-Printer -Name $nom -DriverName $controlador -PortName $nomPort -ErrorAction Stop | Out-Null
    Escriure-Registre ("Afegida '{0}' ({1}) amb '{2}'" -f $nom, $fila.ip, $controlador)

    $extra = ''
    if ($marca.retencio) {
        $extra = Configurar-Sharp $nom $marca (Llegir-CodiDesat)
        if ($extra) { $extra = " ($extra)" }
    }
    return ("Instal·lada amb {0}{1}." -f $controlador, $extra)
}

<#
.SYNOPSIS
Canvia el controlador d'una cua al controlador corresponent al model de GLPI.
.PARAMETER Nom
Nom local exacte de la impressora.
.OUTPUTS
System.String. Nom del controlador aplicat.
.NOTES
Efectes laterals: pot instal·lar el controlador, canvia la cua i reaplica les preferències Sharp.
#>
function Corregir-Controlador([string]$Nom) {
    $pr = @(Get-Printer -ErrorAction SilentlyContinue) | Where-Object { $_.Name -eq $Nom } | Select-Object -First 1
    if (-not $pr) { throw "Aquesta impressora ja no existeix." }
    $ip = [string](Get-PrinterPort -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $pr.PortName } | Select-Object -First 1).PrinterHostAddress
    $fila = $script:Impressores | Where-Object { $ip -and $_.ip -eq $ip } | Select-Object -First 1
    if (-not $fila) { throw "No és a GLPI." }
    $marca = Marca-DeFila $fila
    $patro = Patro-Model $fila $marca
    if (-not $patro) { throw "No es pot saber el model a partir de GLPI." }
    $controlador = Assegurar-Controlador $marca $patro
    if ($controlador -ne $patro) { throw "No s'ha trobat el controlador '$patro'." }
    Set-Printer -Name $pr.Name -DriverName $controlador -ErrorAction Stop
    Escriure-Registre ("Canviat el controlador de '{0}': {1} -> {2}" -f $pr.Name, $pr.DriverName, $controlador)
    if ($marca.retencio) { [void](Configurar-Sharp $pr.Name $marca (Llegir-CodiDesat)) }
    return ("Ara fa servir {0}." -f $controlador)
}

<#
.SYNOPSIS
Elimina una impressora local i el port TCP/IP si ja no està en ús.
.PARAMETER Nom
Nom local exacte de la impressora.
.OUTPUTS
System.String. Confirmació de l'eliminació.
.NOTES
Efectes laterals: elimina la cua i, si escau, el port; conserva el controlador instal·lat.
#>
function Esborrar-Impressora([string]$Nom) {
    $pr = @(Get-Printer -ErrorAction SilentlyContinue) | Where-Object { $_.Name -eq $Nom } | Select-Object -First 1
    if (-not $pr) { throw "Aquesta impressora ja no existeix." }
    if (Es-DeSistema $Nom) { throw "És una impressora del sistema i no s'esborra des d'aquí." }

    $port = $pr.PortName
    Remove-Printer -InputObject $pr -ErrorAction Stop

    # Si el port TCP/IP ja no el fa servir cap impressora, també s'esborra.
    Start-Sleep -Milliseconds 400
    $enUs = @(Get-Printer -ErrorAction SilentlyContinue | Where-Object { $_.PortName -eq $port })
    if ($enUs.Count -eq 0) {
        $p = Get-PrinterPort -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq $port -and $_.PrinterHostAddress } | Select-Object -First 1
        if ($p) { try { Remove-PrinterPort -Name $port -ErrorAction Stop } catch { } }
    }
    Escriure-Registre ("Esborrada '{0}' (port {1})" -f $Nom, $port)
    return "Esborrada."
}

# =================================================================== FINESTRA ==
[xml]$Xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Impressores CPNL" Width="1320" Height="860" MinWidth="1000" MinHeight="600"
        WindowStartupLocation="CenterScreen" FontFamily="Segoe UI" FontSize="13"
        Background="#F5F5F5" Foreground="#242424" UseLayoutRounding="True">
  <Window.Resources>
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Background" Value="White"/>
      <Setter Property="BorderBrush" Value="#E1E1E1"/>
      <Setter Property="Foreground" Value="#242424"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="Padding" Value="12,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="4" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.85"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="BtnPrimari" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="#1B3A6B"/><Setter Property="BorderBrush" Value="#1B3A6B"/><Setter Property="Foreground" Value="White"/>
    </Style>
    <Style x:Key="BtnPerill" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Foreground" Value="#C50F1F"/>
    </Style>
    <Style x:Key="BtnPerillPle" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="#C50F1F"/><Setter Property="BorderBrush" Value="#C50F1F"/><Setter Property="Foreground" Value="White"/>
    </Style>
    <Style x:Key="BtnLink" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="Transparent"/><Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="Foreground" Value="#1B3A6B"/><Setter Property="Padding" Value="4,0"/><Setter Property="Height" Value="24"/>
    </Style>
    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="RadioButton">
            <Border x:Name="b" Background="Transparent" BorderBrush="Transparent" BorderThickness="3,0,0,0" Padding="13,8">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#F3F3F3"/></Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="b" Property="Background" Value="#E6ECF5"/>
                <Setter TargetName="b" Property="BorderBrush" Value="#1B3A6B"/>
                <Setter Property="FontWeight" Value="SemiBold"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Cap" TargetType="TextBlock">
      <Setter Property="FontSize" Value="12"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Foreground" Value="#616161"/><Setter Property="Margin" Value="16,16,16,4"/>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="AutoGenerateColumns" Value="False"/>
      <Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="CanUserDeleteRows" Value="False"/>
      <Setter Property="CanUserResizeRows" Value="False"/>
      <Setter Property="CanUserReorderColumns" Value="False"/>
      <Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="HorizontalGridLinesBrush" Value="#EFEFEF"/>
      <Setter Property="Background" Value="White"/>
      <Setter Property="RowBackground" Value="White"/>
      <Setter Property="BorderBrush" Value="#E1E1E1"/>
      <Setter Property="SelectionMode" Value="Single"/>
      <Setter Property="RowHeaderWidth" Value="0"/>
      <Setter Property="VirtualizingPanel.IsVirtualizingWhenGrouping" Value="True"/>
    </Style>
    <Style TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="#FAFAFA"/><Setter Property="Foreground" Value="#616161"/>
      <Setter Property="FontWeight" Value="SemiBold"/><Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="8,8"/><Setter Property="BorderBrush" Value="#E1E1E1"/>
      <Setter Property="BorderThickness" Value="0,0,0,1"/>
    </Style>
    <Style TargetType="DataGridCell">
      <Setter Property="Padding" Value="8,5"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="DataGridCell">
            <Border Padding="{TemplateBinding Padding}" Background="Transparent"><ContentPresenter VerticalAlignment="Center"/></Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="DataGridRow">
      <Setter Property="MinHeight" Value="40"/>
      <Setter Property="Background" Value="{Binding Fons}"/>
    </Style>
    <Style x:Key="Toast" TargetType="Border">
      <Setter Property="CornerRadius" Value="6"/><Setter Property="Padding" Value="14,9"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions><RowDefinition Height="48"/><RowDefinition Height="*"/></Grid.RowDefinitions>

    <!-- barra superior -->
    <DockPanel Grid.Row="0" Background="#1B3A6B" LastChildFill="True">
      <StackPanel DockPanel.Dock="Left" Orientation="Horizontal" VerticalAlignment="Center" Margin="16,0,0,0">
        <Border Width="26" Height="26" CornerRadius="5" Background="White">
          <TextBlock Text="&#xE749;" FontFamily="Segoe MDL2 Assets" Foreground="#1B3A6B" FontSize="15"
                     HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <TextBlock Text="Impressores CPNL" Foreground="White" FontSize="16" FontWeight="SemiBold" Margin="8,0,0,0" VerticalAlignment="Center"/>
      </StackPanel>
      <TextBlock x:Name="txtUsuari" DockPanel.Dock="Right" Foreground="White" FontSize="12" VerticalAlignment="Center" Margin="0,0,16,0"/>
      <Grid Width="520" HorizontalAlignment="Center" VerticalAlignment="Center">
        <Border Background="White" CornerRadius="4" Height="32" Opacity="0.95"/>
        <TextBlock Text="&#xE721;" FontFamily="Segoe MDL2 Assets" Foreground="#616161" Margin="11,0,0,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
        <TextBlock x:Name="txtCercaPista" Text="Cerca per seu, població, adreça, edifici, sala, nom o IP..." Foreground="#8A8A8A"
                   Margin="34,0,30,0" VerticalAlignment="Center" IsHitTestVisible="False"/>
        <TextBox x:Name="txtCerca" Background="Transparent" BorderThickness="0" Margin="32,0,30,0"
                 VerticalAlignment="Center" FontSize="13"/>
        <Button x:Name="btnNetejaCerca" Style="{StaticResource BtnLink}" HorizontalAlignment="Right" Margin="0,0,4,0"
                Foreground="#616161" Content="&#xE711;" FontFamily="Segoe MDL2 Assets" FontSize="10" Visibility="Collapsed"/>
      </Grid>
    </DockPanel>

    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions><ColumnDefinition Width="250"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

      <!-- barra lateral -->
      <Border Grid.Column="0" Background="White" BorderBrush="#E1E1E1" BorderThickness="0,0,1,0">
        <DockPanel>
          <StackPanel DockPanel.Dock="Top">
            <TextBlock Text="IMPRESSORES" Style="{StaticResource Cap}"/>
            <RadioButton x:Name="rbAfegir" GroupName="nav" Style="{StaticResource Nav}" IsChecked="True">
              <DockPanel><TextBlock x:Name="nAfegir" DockPanel.Dock="Right" Foreground="#616161" FontSize="12" FontWeight="Normal"/>
                <TextBlock Text="Afegir impressores"/></DockPanel>
            </RadioButton>
            <RadioButton x:Name="rbInst" GroupName="nav" Style="{StaticResource Nav}">
              <DockPanel><TextBlock x:Name="nInst" DockPanel.Dock="Right" Foreground="#616161" FontSize="12" FontWeight="Normal"/>
                <TextBlock Text="Instal·lades a l'equip"/></DockPanel>
            </RadioButton>
            <RadioButton x:Name="rbCtrl" GroupName="nav" Style="{StaticResource Nav}">
              <DockPanel><TextBlock x:Name="nCtrl" DockPanel.Dock="Right" Foreground="#616161" FontSize="12" FontWeight="Normal" Text="..."/>
                <TextBlock Text="Controladors"/></DockPanel>
            </RadioButton>
            <TextBlock Text="UBICACIONS" Style="{StaticResource Cap}"/>
          </StackPanel>
          <ListBox x:Name="lbUbicacions" BorderThickness="0" Margin="0,0,0,8" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
            <ListBox.ItemTemplate>
              <DataTemplate>
                <DockPanel Width="200" Margin="6,2">
                  <TextBlock DockPanel.Dock="Left" Text="{Binding Indicador}" Width="14" Foreground="#8A5D00" FontSize="11"/>
                  <TextBlock DockPanel.Dock="Right" Text="{Binding N}" Foreground="#616161" FontSize="11"/>
                  <TextBlock Text="{Binding Nom}" Margin="{Binding Indent}" TextTrimming="CharacterEllipsis"/>
                </DockPanel>
              </DataTemplate>
            </ListBox.ItemTemplate>
          </ListBox>
        </DockPanel>
      </Border>

      <!-- contingut -->
      <Grid Grid.Column="1">
        <!-- AFEGIR -->
        <DockPanel x:Name="pnlAfegir" Margin="24,18,24,0">
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,12">
            <TextBlock Text="Afegir impressores" FontSize="22" FontWeight="SemiBold"/>
            <TextBlock x:Name="txtSubAfegir" Foreground="#616161" VerticalAlignment="Bottom" Margin="14,0,0,3"/>
          </StackPanel>
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,10">
            <ComboBox x:Name="cbMarca" Width="170" Height="30" VerticalContentAlignment="Center"/>
            <CheckBox x:Name="chkAmaga" Content="Amaga les ja instal·lades" Margin="14,0,0,0" VerticalAlignment="Center" Foreground="#616161"/>
            <CheckBox x:Name="chkSenseIp" Content="Mostra les que no tenen IP" Margin="14,0,0,0" VerticalAlignment="Center" Foreground="#616161"/>
            <Button x:Name="btnSelVisibles" Style="{StaticResource BtnLink}" Content="Selecciona les visibles" Margin="14,0,0,0"/>
          </StackPanel>
          <Grid DockPanel.Dock="Top" Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="*"/><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/>
            </Grid.ColumnDefinitions>
            <StackPanel Grid.Column="0" Margin="0,0,8,0">
              <TextBlock Text="Població" Foreground="#616161" FontSize="11" Margin="0,0,0,3"/>
              <TextBox x:Name="txtTown" Height="28" VerticalContentAlignment="Center"/>
            </StackPanel>
            <StackPanel Grid.Column="1" Margin="0,0,8,0">
              <TextBlock Text="Adreça" Foreground="#616161" FontSize="11" Margin="0,0,0,3"/>
              <TextBox x:Name="txtAddress" Height="28" VerticalContentAlignment="Center"/>
            </StackPanel>
            <StackPanel Grid.Column="2" Margin="0,0,8,0">
              <TextBlock Text="SEU" Foreground="#616161" FontSize="11" Margin="0,0,0,3"/>
              <TextBox x:Name="txtBuilding" Height="28" VerticalContentAlignment="Center"/>
            </StackPanel>
            <StackPanel Grid.Column="3">
              <TextBlock Text="CPNL" Foreground="#616161" FontSize="11" Margin="0,0,0,3"/>
              <TextBox x:Name="txtRoom" Height="28" VerticalContentAlignment="Center"/>
            </StackPanel>
          </Grid>
          <Border DockPanel.Dock="Bottom" Background="White" BorderBrush="#E1E1E1" BorderThickness="0,1,0,0" Margin="-24,0,-24,0" Padding="24,10">
            <DockPanel>
              <Button x:Name="btnInstallar" DockPanel.Dock="Right" Style="{StaticResource BtnPrimari}" Content="Instal·la les seleccionades" Margin="8,0,0,0"/>
              <Button x:Name="btnDesmarca" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Desmarca-les"/>
              <TextBlock x:Name="txtSel" FontWeight="SemiBold" VerticalAlignment="Center" Text="Cap impressora seleccionada"/>
              <ProgressBar x:Name="pbProg" Height="6" Width="300" Margin="16,0,0,0" HorizontalAlignment="Left" Visibility="Collapsed" Foreground="#1B3A6B"/>
            </DockPanel>
          </Border>
          <DataGrid x:Name="dgImp" Margin="0,0,0,12">
            <DataGrid.GroupStyle>
              <GroupStyle>
                <GroupStyle.HeaderTemplate>
                  <DataTemplate>
                    <Border Background="#FAFAFA" BorderBrush="#E1E1E1" BorderThickness="0,0,0,1" Padding="12,7">
                      <DockPanel>
                        <Button DockPanel.Dock="Right" Style="{StaticResource BtnLink}" Uid="selgrup" Tag="{Binding Name}" Content="Selecciona / desmarca"/>
                        <TextBlock VerticalAlignment="Center" TextTrimming="CharacterEllipsis">
                          <Run Text="{Binding Name, Mode=OneWay}" FontWeight="SemiBold"/>
                          <Run Text="   "/>
                          <Run Text="{Binding ItemCount, Mode=OneWay}" Foreground="#616161"/>
                        </TextBlock>
                      </DockPanel>
                    </Border>
                  </DataTemplate>
                </GroupStyle.HeaderTemplate>
              </GroupStyle>
            </DataGrid.GroupStyle>
            <DataGrid.Columns>
              <DataGridTemplateColumn Width="44">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <CheckBox Uid="chk" IsChecked="{Binding Sel, Mode=OneWay}" IsEnabled="{Binding Seleccionable, Mode=OneWay}" HorizontalAlignment="Center"/>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTemplateColumn Header="Impressora" Width="*">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <StackPanel>
                      <TextBlock Text="{Binding Etiqueta}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                      <TextBlock Text="★ Recomanada" Visibility="{Binding VisRecomanada}" Foreground="#8A5D00" FontSize="11" FontWeight="SemiBold"/>
                      <TextBlock Text="{Binding NomOriginal}" Visibility="{Binding VisNomOriginal}" Foreground="#616161" FontSize="11" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTextColumn Header="IP" Binding="{Binding IP}" Width="130" FontFamily="Consolas"/>
              <DataGridTemplateColumn Header="Marca" Width="150">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <Grid>
                      <Border Visibility="{Binding VisMarca}" Background="#E6ECF5" CornerRadius="10" Padding="8,2" HorizontalAlignment="Left">
                        <TextBlock Text="{Binding MarcaNom}" Foreground="#1B3A6B" FontWeight="SemiBold" FontSize="12"/>
                      </Border>
                      <ComboBox Uid="marca" Visibility="{Binding VisTria}" Height="26"
                                ItemsSource="{Binding DataContext.Marques, RelativeSource={RelativeSource AncestorType=Window}}"
                                DisplayMemberPath="nom" SelectedValuePath="clau" SelectedValue="{Binding MarcaTriada, Mode=OneWay}"/>
                    </Grid>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTemplateColumn Header="Estat" Width="260">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <StackPanel>
                      <Border Visibility="{Binding VisEstat}" Background="{Binding EstatFons}" CornerRadius="3" Padding="7,1" HorizontalAlignment="Left">
                        <TextBlock Text="{Binding EstatText}" Foreground="{Binding EstatColor}" FontWeight="SemiBold" FontSize="11"/>
                      </Border>
                      <TextBlock Text="{Binding EstatMsg}" Foreground="#616161" FontSize="11.5" TextWrapping="Wrap"/>
                    </StackPanel>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>

        <!-- INSTAL·LADES -->
        <DockPanel x:Name="pnlInst" Margin="24,18,24,0" Visibility="Collapsed">
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,12">
            <TextBlock Text="Instal·lades a l'equip" FontSize="22" FontWeight="SemiBold"/>
            <TextBlock x:Name="txtSubInst" Foreground="#616161" VerticalAlignment="Bottom" Margin="14,0,0,3"/>
          </StackPanel>
          <DockPanel DockPanel.Dock="Top" Margin="0,0,0,10">
            <Button x:Name="btnActualitza" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Actualitza" Margin="8,0,0,0"/>
            <Button x:Name="btnCodi" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Codi Sharp"/>
            <CheckBox x:Name="chkSistema" Content="Mostra les del sistema (PDF, XPS, Fax...)" VerticalAlignment="Center" Foreground="#616161"/>
          </DockPanel>
          <Border DockPanel.Dock="Bottom" Background="White" BorderBrush="#E1E1E1" BorderThickness="0,1,0,0" Margin="-24,0,-24,0" Padding="24,10">
            <DockPanel>
              <Button x:Name="btnEsborrar" DockPanel.Dock="Right" Style="{StaticResource BtnPerillPle}" Content="Esborra les seleccionades" Margin="8,0,0,0"/>
              <Button x:Name="btnDesmarcaInst" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Desmarca-les"/>
              <TextBlock x:Name="txtSelInst" FontWeight="SemiBold" VerticalAlignment="Center" Text="Cap impressora seleccionada"/>
            </DockPanel>
          </Border>
          <DataGrid x:Name="dgInst" Margin="0,0,0,12">
            <DataGrid.Columns>
              <DataGridTemplateColumn Width="44">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <CheckBox Uid="chk" IsChecked="{Binding Sel, Mode=OneWay}" IsEnabled="{Binding Seleccionable, Mode=OneWay}" HorizontalAlignment="Center"/>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTemplateColumn Header="Nom" Width="*">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <StackPanel>
                      <TextBlock Text="{Binding Nom}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                      <TextBlock Text="{Binding Port}" Foreground="#616161" FontSize="12"/>
                      <TextBlock Text="{Binding EstatMsg}" Foreground="#C50F1F" FontSize="11.5" TextWrapping="Wrap"/>
                    </StackPanel>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTemplateColumn Header="Ubicació (GLPI)" Width="200">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <Border Background="#F0F0F0" CornerRadius="3" Padding="6,1" HorizontalAlignment="Left">
                      <TextBlock Text="{Binding Seu}" Foreground="#616161" FontSize="11"/>
                    </Border>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTextColumn Header="IP" Binding="{Binding IP}" Width="130" FontFamily="Consolas"/>
              <DataGridTemplateColumn Header="Controlador" Width="240">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <StackPanel>
                      <TextBlock Text="{Binding Controlador}" TextWrapping="Wrap" FontSize="12.5"/>
                      <StackPanel Orientation="Horizontal" Visibility="{Binding VisEsperat}" Margin="0,3,0,0">
                        <Border Background="#FFF4CE" CornerRadius="3" Padding="6,1" ToolTip="{Binding Esperat}">
                          <TextBlock Text="No és el del model" Foreground="#8A5D00" FontWeight="SemiBold" FontSize="11"/>
                        </Border>
                        <Button Style="{StaticResource BtnLink}" Uid="corregeix" Content="Corregeix" Height="20"/>
                      </StackPanel>
                    </StackPanel>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
              <DataGridTemplateColumn Width="110">
                <DataGridTemplateColumn.CellTemplate>
                  <DataTemplate>
                    <Button Style="{StaticResource BtnPerill}" Uid="esborra" Content="Esborra" Height="28" Visibility="{Binding VisEsborra}"/>
                  </DataTemplate>
                </DataGridTemplateColumn.CellTemplate>
              </DataGridTemplateColumn>
            </DataGrid.Columns>
          </DataGrid>
        </DockPanel>

        <!-- CONTROLADORS -->
        <DockPanel x:Name="pnlCtrl" Margin="24,18,24,12" Visibility="Collapsed">
          <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="0,0,0,12">
            <TextBlock Text="Controladors" FontSize="22" FontWeight="SemiBold"/>
            <TextBlock Text="Controladors genèrics per marca" Foreground="#616161" VerticalAlignment="Bottom" Margin="14,0,0,3"/>
          </StackPanel>
          <Border DockPanel.Dock="Top" Background="#E8F1FB" BorderBrush="#B6D3F2" BorderThickness="1" CornerRadius="4" Padding="14,10" Margin="0,0,0,12">
            <TextBlock x:Name="txtInfoCtrl" TextWrapping="Wrap" Foreground="#0A3D6E" FontSize="12.5"/>
          </Border>
          <DockPanel DockPanel.Dock="Top" Margin="0,0,0,12">
            <Button x:Name="btnComprova" DockPanel.Dock="Right" Style="{StaticResource Btn}" Content="Torna a comprovar"/>
            <TextBlock/>
          </DockPanel>
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <ItemsControl x:Name="icCtrl">
              <ItemsControl.ItemsPanel><ItemsPanelTemplate><WrapPanel/></ItemsPanelTemplate></ItemsControl.ItemsPanel>
              <ItemsControl.ItemTemplate>
                <DataTemplate>
                  <Border Width="340" Margin="0,0,16,16" Background="White" BorderBrush="#E1E1E1" BorderThickness="1" CornerRadius="6" Padding="16,14">
                    <StackPanel>
                      <DockPanel>
                        <Border DockPanel.Dock="Right" Background="{Binding EstatFons}" CornerRadius="3" Padding="7,1">
                          <TextBlock Text="{Binding EstatText}" Foreground="{Binding EstatColor}" FontWeight="SemiBold" FontSize="11"/>
                        </Border>
                        <TextBlock Text="{Binding nom}" FontSize="15" FontWeight="SemiBold"/>
                      </DockPanel>
                      <TextBlock Text="Controlador genèric" Foreground="#616161" FontSize="12" Margin="0,8,0,0"/>
                      <TextBlock Text="{Binding nota}" TextWrapping="Wrap"/>
                      <TextBlock Text="{Binding DetallK}" Foreground="#616161" FontSize="12" Margin="0,8,0,0"/>
                      <TextBlock Text="{Binding DetallV}" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12"/>
                      <TextBlock Foreground="#616161" FontSize="12" Margin="0,8,0,0">
                        <Run Text="Impressores de GLPI d'aquesta marca: "/><Run Text="{Binding usos, Mode=OneWay}" FontWeight="SemiBold"/>
                      </TextBlock>
                      <Button Style="{StaticResource Btn}" Uid="descarrega" Tag="{Binding descarrega}" Content="Pàgina de descàrrega"
                              HorizontalAlignment="Left" Height="28" Margin="0,10,0,0"/>
                    </StackPanel>
                  </Border>
                </DataTemplate>
              </ItemsControl.ItemTemplate>
            </ItemsControl>
          </ScrollViewer>
        </DockPanel>

        <!-- avís flotant -->
        <Border x:Name="toast" Style="{StaticResource Toast}" Background="#1B3A6B" HorizontalAlignment="Center"
                VerticalAlignment="Bottom" Margin="0,0,0,70" Visibility="Collapsed" MaxWidth="640">
          <TextBlock x:Name="txtToast" Foreground="White" TextWrapping="Wrap"/>
        </Border>
      </Grid>
    </Grid>
  </Grid>
</Window>
'@

$Finestra = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $Xaml))
$UI = @{}
foreach ($n in $Xaml.SelectNodes('//*[@*[local-name()="Name"]]')) {
    $nom = $n.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml')
    if ($nom) { $UI[$nom] = $Finestra.FindName($nom) }
}

# ============================================================ ESTAT I DADES ==
$script:ErrorGlpi = ''
$script:UbicacioGlpi = ''
$script:IdUbicacioGlpi = ''
$script:UbicacionsGlpi = New-Object System.Collections.ArrayList
$script:Impressores = New-Object System.Collections.ArrayList
try { $script:Impressores = Carregar-Impressores }
catch {
    $script:ErrorGlpi = $_.Exception.Message
    Escriure-Registre ("ERROR llegint impressores de GLPI: {0}" -f $_.Exception.Message)
}
if (-not $script:ErrorGlpi) {
    $codiDesat = Llegir-CodiDesat
    if (-not [string]::IsNullOrEmpty($codiDesat)) {
        Escriure-Registre 'Ja hi ha un codi Sharp desat localment; es manté.'
    }
    elseif ($script:CodiGlpi -match '^[\w.@-]{1,32}$') {
        try {
            Desar-Codi $script:CodiGlpi
            Escriure-Registre 'Codi Sharp desat des del comentari de GLPI.'
        }
        catch {
            Escriure-Registre ("AVÍS: no s'ha pogut desar el codi Sharp de GLPI: {0}" -f $_.Exception.Message)
        }
    }
    elseif ($script:ConsultaUsuariGlpiFallida) {
        Escriure-Registre 'No s''ha pogut obtenir el codi Sharp de GLPI; es demanarà si cal.'
    }
    elseif (-not $script:UsuariGlpiTrobat) {
        Escriure-Registre 'No s''ha trobat l''usuari a GLPI; es demanarà el codi Sharp.'
    }
    elseif ([string]::IsNullOrWhiteSpace($script:CodiGlpi)) {
        Escriure-Registre 'El comentari de l''usuari a GLPI és buit; es demanarà el codi Sharp.'
    }
    else {
        Escriure-Registre 'El comentari de l''usuari a GLPI no té un format de codi Sharp vàlid; es demanarà el codi.'
    }
}
$script:PerId = @{}
foreach ($d in $script:Impressores) { $script:PerId[$d.id] = $d }

$script:Vista = 'afegir'
$script:Cerca = @{ afegir = ''; installades = '' }
$script:Ubicacio = ''
$script:Ocupat = $false
$script:Files = New-Object System.Collections.ObjectModel.ObservableCollection[object]
$script:FilesInst = New-Object System.Collections.ObjectModel.ObservableCollection[object]
$script:IpsInst = @{}
$script:EstatCtrl = $null
$script:Temporitzador = $null

$Colors = @{
    ok     = @('#DFF3E2', '#107C10'); err  = @('#FDE7E9', '#C50F1F'); act = @('#E8F1FB', '#0F6CBD')
    risk   = @('#FFF4CE', '#8A5D00'); none = @('#F0F0F0', '#555555')
}

<#
.SYNOPSIS
Normalitza text de cerca traient accents i punts volats i convertint-lo a minúscules.
.PARAMETER Text
Text introduït o dades que es volen indexar.
.OUTPUTS
System.String. Text comparable sense diacrítics.
.NOTES
Efectes laterals: cap.
#>
function Normalitzar-Text([string]$Text) {
    if (-not $Text) { return '' }
    $d = $Text.Normalize([Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($c in $d.ToCharArray()) {
        if ([Globalization.CharUnicodeInfo]::GetUnicodeCategory($c) -ne [Globalization.UnicodeCategory]::NonSpacingMark -and $c -ne [char]0x00B7) { [void]$sb.Append($c) }
    }
    return $sb.ToString().ToLowerInvariant()
}

<#
.SYNOPSIS
Divideix la consulta en termes i expandeix els sinònims configurats.
.PARAMETER Text
Text de cerca introduït.
.OUTPUTS
System.String[]. Termes normalitzats que han de coincidir tots.
.NOTES
Efectes laterals: cap.
#>
function Termes-Cerca([string]$Text) {
    $q = ' ' + (Normalitzar-Text $Text) + ' '
    if ($Config.sinonims) {
        foreach ($p in $Config.sinonims.PSObject.Properties) {
            $q = $q.Replace(' ' + (Normalitzar-Text $p.Name) + ' ', ' ' + (Normalitzar-Text $p.Value) + ' ')
        }
    }
    return @($q.Split(' ', [StringSplitOptions]::RemoveEmptyEntries))
}

<#
.SYNOPSIS
Comprova que els camps de detall d'ubicació coincideixin amb els filtres parcials.
.PARAMETER Item
Impressora normalitzada o ubicació GLPI.
.OUTPUTS
System.Boolean.
.NOTES
Efectes laterals: llegeix els quatre filtres de detall de la interfície.
#>
function Matches-LocationFilters($Item) {
    foreach ($pair in @(
        [pscustomobject]@{ Control = 'txtTown'; Field = 'town' },
        [pscustomobject]@{ Control = 'txtAddress'; Field = 'address' },
        [pscustomobject]@{ Control = 'txtBuilding'; Field = 'building' },
        [pscustomobject]@{ Control = 'txtRoom'; Field = 'room' }
    )) {
        $needle = Normalitzar-Text ([string]$UI[$pair.Control].Text)
        if (-not $needle) { continue }
        $value = Normalitzar-Text ([string](Get-GlpiPropertyValue $Item @($pair.Field)))
        if (-not $value.Contains($needle)) { return $false }
    }
    return $true
}

<#
.SYNOPSIS
Indica si una impressora és a la ubicació GLPI de l'usuari actual.
.PARAMETER Printer
Impressora GLPI normalitzada.
.OUTPUTS
System.Boolean.
.NOTES
Efectes laterals: cap.
#>
function Es-UbicacioUsuari($Printer) {
    if ($script:IdUbicacioGlpi) { return ([string]$Printer.idUbicacio -eq [string]$script:IdUbicacioGlpi) }
    return [bool]($script:UbicacioGlpi -and $Printer.oficinaCurta -ieq $script:UbicacioGlpi)
}

<#
.SYNOPSIS
Retorna el nom de presentació d'una clau de marca.
.PARAMETER Clau
Clau tècnica de marca.
.OUTPUTS
System.String. Nom llegible o la mateixa clau si no existeix.
.NOTES
Efectes laterals: cap.
#>
function Nom-Marca([string]$Clau) {
    $m = $Config.marques | Where-Object { $_.clau -eq $Clau } | Select-Object -First 1
    if ($m) { return $m.nom }
    return $Clau
}

<#
.SYNOPSIS
Tria la marca seleccionada manualment o la que s'ha detectat a GLPI.
.PARAMETER F
Fila observable de la graella d'impressores.
.OUTPUTS
System.String. Clau de marca efectiva o cadena buida.
.NOTES
Efectes laterals: cap.
#>
function Marca-Efectiva($F) { if ($F.MarcaTriada) { return $F.MarcaTriada } return $F.Dades.marca }

<#
.SYNOPSIS
Actualitza l'estat visual i la seleccionabilitat d'una fila d'impressora.
.PARAMETER F
Fila observable que es reflecteix a la graella.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: modifica les propietats de presentació de la fila.
#>
function Actualitzar-Fila($F) {
    $d = $F.Dades
    $F.Installada = [bool]($d.ip -and $script:IpsInst.ContainsKey($d.ip))
    $F.Seleccionable = [bool]($d.instalable -and -not $F.Installada -and -not $script:Ocupat)
    if (-not $F.Seleccionable -and -not $script:Ocupat) { $F.Sel = $false }
    $c = $null; $text = ''; $msg = ''
    switch ($F.Estat) {
        'treball' { $c = $Colors.act; $text = 'Instal·lant...' }
        'ok'      { $c = $Colors.ok;  $text = 'Instal·lada'; $msg = $F.Missatge }
        'err'     { $c = $Colors.err; $text = 'Error'; $msg = $F.Missatge }
        default {
            if ($F.Installada) {
                $c = $Colors.ok; $text = 'Instal·lada'
                $nomEq = $script:IpsInst[$d.ip]
                if ($nomEq -ne $d.nomImpressora) { $msg = 'com a "' + $nomEq + '"' }
            }
            elseif (-not $d.instalable) { $c = $Colors.none; $text = 'Sense IP' }
            elseif ($d.avis) { $c = $Colors.risk; $text = $d.avis }
        }
    }
    if ($c) { $F.EstatFons = $c[0]; $F.EstatColor = $c[1]; $F.VisEstat = 'Visible' } else { $F.VisEstat = 'Collapsed' }
    $F.EstatText = $text
    $F.EstatMsg = $msg
    if ($F.Sel) { $F.Fons = '#EBF3FC' }
    elseif ($F.Estat -eq 'err') { $F.Fons = '#FDE7E9' }
    elseif ($F.Estat -eq 'ok' -or $F.Installada) { $F.Fons = '#E9F6EC' }
    elseif ($F.Recomanada) { $F.Fons = '#FFF4CE' }
    else { $F.Fons = 'White' }
}

<#
.SYNOPSIS
Crea les files de la vista d'impressores GLPI i marca les recomanades.
.OUTPUTS
Cap.
.NOTES
Paràmetres: cap. Efectes laterals: buida i omple la col·lecció observable de files.
#>
function Crear-Files {
    $script:Files.Clear()
    $recomanadesSharp = @($script:Impressores | Where-Object {
        $_.instalable -and (Es-UbicacioUsuari $_) -and $_.marca -eq 'SHARP'
    })
    $recomanadesAltres = @($script:Impressores | Where-Object {
        $_.instalable -and (Es-UbicacioUsuari $_) -and $_.marca -ne 'SHARP'
    })
    $restants = @($script:Impressores | Where-Object {
        -not ($_.instalable -and (Es-UbicacioUsuari $_))
    })
    foreach ($d in ($recomanadesSharp + $recomanadesAltres + $restants)) {
        $recomanada = [bool]($d.instalable -and (Es-UbicacioUsuari $d))
        $f = [pscustomobject]@{
            Id = $d.id; Dades = $d
            Grup = $d.oficinaCurta
            Etiqueta = $d.nomImpressora
            Recomanada = $recomanada
            VisRecomanada = $(if ($recomanada) { 'Visible' } else { 'Collapsed' })
            NomOriginal = $d.nomGlpi
            VisNomOriginal = $(if ($d.nomGlpi) { 'Visible' } else { 'Collapsed' })
            IP = $(if ($d.ip) { $d.ip } else { '—' })
            MarcaNom = (Nom-Marca $d.marca); MarcaTriada = ''
            VisMarca = $(if ($d.marca -or -not $d.instalable) { 'Visible' } else { 'Collapsed' })
            VisTria = $(if (-not $d.marca -and $d.instalable) { 'Visible' } else { 'Collapsed' })
            Sel = $false; Seleccionable = $false; Installada = $false
            Estat = ''; Missatge = ''
            EstatText = ''; EstatFons = '#FFFFFF'; EstatColor = '#242424'; EstatMsg = ''; VisEstat = 'Collapsed'
            Fons = 'White'
            Text = (Normalitzar-Text (@($d.oficina, $d.oficinaCurta, $d.town, $d.address, $d.building, $d.room,
                    $d.fabricant, $d.ip, $d.model, $d.modelOriginal,
                    $d.nomGlpi, $d.serial, $d.notes, $d.etiqueta, $d.nomImpressora, $d.marca, 'cnl cpnl') -join ' '))
        }
        if (-not $d.marca -and -not $d.instalable) { $f.MarcaNom = 'Desconeguda' }
        Actualitzar-Fila $f
        $script:Files.Add($f)
    }
}

<#
.SYNOPSIS
Refresca la vista local d'impressores i indexa les cues pels seus ports IP.
.OUTPUTS
Cap.
.NOTES
Paràmetres: cap. Efectes laterals: consulta PrintManagement i reconstrueix col·leccions observables.
#>
function Recarregar-Installades {
    $llista = Obtenir-Installades
    $script:IpsInst = @{}
    foreach ($p in $llista) { if ($p.ip -and -not $script:IpsInst.ContainsKey($p.ip)) { $script:IpsInst[$p.ip] = $p.nom } }
    $script:FilesInst.Clear()
    foreach ($p in $llista) {
        $seu = $p.seu
        if (-not $seu) { $seu = $(if ($p.sistema) { 'Sistema' } else { 'No és a GLPI' }) }
        $script:FilesInst.Add([pscustomobject]@{
            Nom = $p.nom; Port = 'Port: ' + $p.port; Seu = $seu; IP = $(if ($p.ip) { $p.ip } else { '—' })
            Controlador = $p.controlador; Esperat = $p.esperat
            VisEsperat = $(if ($p.esperat) { 'Visible' } else { 'Collapsed' })
            VisEsborra = $(if ($p.sistema) { 'Collapsed' } else { 'Visible' })
            Sistema = [bool]$p.sistema; Sel = $false; Seleccionable = (-not $p.sistema)
            EstatMsg = ''; Fons = 'White'
            Text = (Normalitzar-Text (@($p.nom, $p.seu, $p.ip, $p.port, $p.controlador) -join ' '))
        })
    }
    foreach ($f in $script:Files) { Actualitzar-Fila $f }
}

# --------------------------------------------------------------- vistes ------
$script:VistaImp = [System.Windows.Data.CollectionViewSource]::GetDefaultView($script:Files)
$script:VistaImp.GroupDescriptions.Add((New-Object System.Windows.Data.PropertyGroupDescription 'Grup'))
$script:VistaImp.Filter = [Predicate[object]]{
    param($f)
    if (-not $UI.chkSenseIp.IsChecked -and -not $f.Dades.instalable) { return $false }
    if ($script:Ubicacio -eq '__sense_ubicacio__' -and $f.Dades.idUbicacio) { return $false }
    if ($script:Ubicacio -and $script:Ubicacio -ne '__sense_ubicacio__' -and
        [string]$f.Dades.idUbicacio -ne [string]$script:Ubicacio) { return $false }
    if (-not (Matches-LocationFilters $f.Dades)) { return $false }
    $mf = [string]$UI.cbMarca.SelectedValue
    if ($mf -and (Marca-Efectiva $f) -ne $mf) { return $false }
    if ($UI.chkAmaga.IsChecked -and $f.Installada -and -not $f.Estat) { return $false }
    foreach ($t in (Termes-Cerca $script:Cerca.afegir)) { if (-not $f.Text.Contains($t)) { return $false } }
    return $true
}
$script:VistaInst = [System.Windows.Data.CollectionViewSource]::GetDefaultView($script:FilesInst)
$script:VistaInst.Filter = [Predicate[object]]{
    param($p)
    if ($p.Sistema -and -not $UI.chkSistema.IsChecked) { return $false }
    foreach ($t in (Termes-Cerca $script:Cerca.installades)) { if (-not $p.Text.Contains($t)) { return $false } }
    return $true
}
$UI.dgImp.ItemsSource = $script:VistaImp
$UI.dgInst.ItemsSource = $script:VistaInst

<#
.SYNOPSIS
Cedeix breument el fil a Dispatcher perquè WPF pugui processar la interfície.
.OUTPUTS
Cap.
.NOTES
Paràmetres: cap. Efectes laterals: processa la cua de missatges de la finestra.
#>
function Bombejar { $Finestra.Dispatcher.Invoke([Action] {}, [System.Windows.Threading.DispatcherPriority]::Background) }

<#
.SYNOPSIS
Mostra un avís temporal a la finestra.
.PARAMETER Text
Missatge que es mostrarà.
.PARAMETER EsError
Indica si l'avís és d'error i ha de durar més.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: actualitza el toast i crea/reinicia un DispatcherTimer.
#>
function Avis([string]$Text, [bool]$EsError = $false) {
    $UI.txtToast.Text = $Text
    $UI.toast.Background = $(if ($EsError) { '#A4262C' } else { '#1B3A6B' })
    $UI.toast.Visibility = 'Visible'
    if ($script:Temporitzador) { $script:Temporitzador.Stop() }
    $script:Temporitzador = New-Object System.Windows.Threading.DispatcherTimer
    $script:Temporitzador.Interval = [TimeSpan]::FromSeconds($(if ($EsError) { 8 } else { 4 }))
    $script:Temporitzador.Add_Tick({ $UI.toast.Visibility = 'Collapsed'; $script:Temporitzador.Stop() })
    $script:Temporitzador.Start()
}

<#
.SYNOPSIS
Forma un comptador amb la forma singular o plural indicada.
.PARAMETER N
Quantitat.
.PARAMETER U
Text en singular.
.PARAMETER P
Text en plural.
.OUTPUTS
System.String. Quantitat i forma gramatical corresponent.
.NOTES
Efectes laterals: cap.
#>
function Pl([int]$N, [string]$U, [string]$P) { if ($N -eq 1) { return "$N $U" } return "$N $P" }

<#
.SYNOPSIS
Recalcula filtres, comptadors, seleccions i estats visibles de les vistes.
.OUTPUTS
Cap.
.NOTES
Paràmetres: cap. Efectes laterals: refresca CollectionView i propietats dels controls WPF.
#>
function Pintar {
    $script:VistaImp.Refresh()
    $script:VistaInst.Refresh()

    $visibles = @($script:VistaImp | ForEach-Object { $_ })
    $totes = @($script:Files | Where-Object { $_.Dades.instalable }).Count
    $UI.txtSubAfegir.Text = '{0} · GLPI' -f (Pl $visibles.Count 'impressora' 'impressores')
    $nSel = @($script:Files | Where-Object { $_.Sel }).Count
    if (-not $script:Ocupat) {
        $UI.txtSel.Text = $(if ($nSel) { Pl $nSel 'impressora seleccionada' 'impressores seleccionades' } else { 'Cap impressora seleccionada' })
    }
    $UI.btnInstallar.IsEnabled = ($nSel -gt 0 -and -not $script:Ocupat)
    $UI.btnDesmarca.IsEnabled = ($nSel -gt 0 -and -not $script:Ocupat)
    $UI.btnSelVisibles.IsEnabled = -not $script:Ocupat

    $totalInst = @($script:FilesInst | Where-Object { $UI.chkSistema.IsChecked -or -not $_.Sistema }).Count
    $visInst = @($script:VistaInst | ForEach-Object { $_ }).Count
    $UI.txtSubInst.Text = '{0} · {1}' -f $env:COMPUTERNAME, $(if ($visInst -lt $totalInst) { "$visInst de $(Pl $totalInst 'impressora' 'impressores') (filtrades)" } else { Pl $totalInst 'impressora' 'impressores' })
    $nSelI = @($script:FilesInst | Where-Object { $_.Sel }).Count
    if (-not $script:Ocupat) {
        $UI.txtSelInst.Text = $(if ($nSelI) { Pl $nSelI 'impressora seleccionada' 'impressores seleccionades' } else { 'Cap impressora seleccionada' })
    }
    $UI.btnEsborrar.IsEnabled = ($nSelI -gt 0 -and -not $script:Ocupat)
    $UI.btnDesmarcaInst.IsEnabled = ($nSelI -gt 0 -and -not $script:Ocupat)

    $UI.nAfegir.Text = [string]$totes
    $UI.nInst.Text = [string]@($script:FilesInst | Where-Object { -not $_.Sistema }).Count
    if ($script:EstatCtrl) {
        $falten = @($script:EstatCtrl | Where-Object { $_.usos -gt 0 -and -not $_.installat -and -not $_.paquet }).Count
        $UI.nCtrl.Text = $(if ($falten) { "$falten falten" } else { 'OK' })
        $UI.nCtrl.Foreground = $(if ($falten) { '#C50F1F' } else { '#616161' })
    }
    $codi = Llegir-CodiDesat
    $UI.btnCodi.Content = $(if ($codi) { "Codi Sharp: $codi" } else { 'Codi Sharp: (sense codi)' })
    $UI.btnNetejaCerca.Visibility = $(if ($UI.txtCerca.Text) { 'Visible' } else { 'Collapsed' })
    $UI.txtCercaPista.Visibility = $(if ($UI.txtCerca.Text) { 'Collapsed' } else { 'Visible' })
}

<#
.SYNOPSIS
Construeix la llista jeràrquica d'ubicacions, destacant la ubicació de l'usuari.
.OUTPUTS
Cap.
.NOTES
Paràmetres: cap. Efectes laterals: reemplaça l'origen de dades del ListBox d'ubicacions.
#>
function Pintar-Ubicacions {
    $comptadors = @{}
    $filesComptables = @($script:Files | Where-Object {
        ($_.Dades.instalable -or $UI.chkSenseIp.IsChecked) -and (Matches-LocationFilters $_.Dades)
    })
    foreach ($fila in $filesComptables) {
        $id = [string]$fila.Dades.idUbicacio
        if (-not $id) { continue }
        if (-not $comptadors.ContainsKey($id)) { $comptadors[$id] = 0 }
        $comptadors[$id]++
    }
    $items = New-Object System.Collections.ArrayList
    [void]$items.Add([pscustomobject]@{ Nom = 'Totes'; N = ''; Valor = '' })
    foreach ($location in $script:UbicacionsGlpi) {
        $name = Netejar ([string](Get-GlpiPropertyValue $location @('name')))
        if (-not $name -or $name -ieq 'CPNL' -or -not (Matches-LocationFilters $location)) { continue }
        $id = [string](Get-GlpiPropertyValue $location @('id'))
        $level = [int](Get-GlpiPropertyValue $location @('level'))
        $indent = [Math]::Max(0, $level - 2) * 12
        $isUserLocation = $false
        if ($script:IdUbicacioGlpi) { $isUserLocation = ($id -eq [string]$script:IdUbicacioGlpi) }
        elseif ($script:UbicacioGlpi) { $isUserLocation = ($name -ieq $script:UbicacioGlpi) }
        $count = if ($comptadors.ContainsKey($id)) { $comptadors[$id] } else { 0 }
        if ($count -eq 0) { continue }
        [void]$items.Add([pscustomobject]@{
            Nom = $name; N = $count; Valor = $id
            Indicador = $(if ($isUserLocation) { '★' } else { '' })
            Indent = [System.Windows.Thickness]::new($indent, 0, 0, 0)
        })
    }
    $selectedLocation = $script:Ubicacio
    $UI.lbUbicacions.ItemsSource = $items
    if ($selectedLocation) {
        $selectedItem = $items | Where-Object { $_.Valor -eq $selectedLocation } | Select-Object -First 1
        $UI.lbUbicacions.SelectedItem = $(if ($selectedItem) { $selectedItem } else { $items[0] })
    }
}

<#
.SYNOPSIS
Actualitza la vista de disponibilitat dels controladors per marca.
.PARAMETER Refresca
Si és cert, invalida la memòria cau abans de consultar els paquets.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: consulta el sistema i disc; canvia cursor, col·lecció visual i notificacions.
#>
function Pintar-Controladors([bool]$Refresca) {
    $Finestra.Cursor = [System.Windows.Input.Cursors]::Wait; Bombejar
    try {
        $llista = Estat-Controladors $Refresca
        $items = New-Object System.Collections.ArrayList
        foreach ($c in $llista) {
            $o = [pscustomobject]$c
            if ($c.installat) { $col = $Colors.ok; $t = 'Instal·lat'; $k = "Controlador a l'equip"; $v = $c.installat }
            elseif ($c.paquet) { $col = $Colors.act; $t = 'A punt'; $k = "S'instal·larà quan calgui, des de"; $v = $c.paquet }
            elseif ($c.usos -gt 0) { $col = $Colors.err; $t = 'Falta'; $k = 'Cal descarregar-lo i descomprimir-lo a'; $v = $c.carpeta }
            else { $col = $Colors.none; $t = 'No cal'; $k = 'Carpeta'; $v = $c.carpeta }
            $o | Add-Member -NotePropertyName EstatText -NotePropertyValue $t
            $o | Add-Member -NotePropertyName EstatFons -NotePropertyValue $col[0]
            $o | Add-Member -NotePropertyName EstatColor -NotePropertyValue $col[1]
            $o | Add-Member -NotePropertyName DetallK -NotePropertyValue $k
            $o | Add-Member -NotePropertyName DetallV -NotePropertyValue $v
            [void]$items.Add($o)
        }
        $script:EstatCtrl = $llista
        $UI.icCtrl.ItemsSource = $items
    } catch { Avis $_.Exception.Message $true }
    finally { $Finestra.Cursor = $null }
    Pintar
}

<#
.SYNOPSIS
Canvia entre les vistes d'afegir, instal·lades i controladors.
.PARAMETER V
Identificador intern de la vista de destinació.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: desa/restaura el text de cerca i canvia la visibilitat de controls.
#>
function Canviar-Vista([string]$V) {
    $script:Cerca[$script:Vista] = $UI.txtCerca.Text
    $script:Vista = $V
    $UI.pnlAfegir.Visibility = $(if ($V -eq 'afegir') { 'Visible' } else { 'Collapsed' })
    $UI.pnlInst.Visibility = $(if ($V -eq 'installades') { 'Visible' } else { 'Collapsed' })
    $UI.pnlCtrl.Visibility = $(if ($V -eq 'controladors') { 'Visible' } else { 'Collapsed' })
    $UI.txtCerca.IsEnabled = ($V -ne 'controladors')
    $UI.txtCerca.Text = $(if ($V -eq 'controladors') { '' } else { $script:Cerca[$V] })
    $UI.txtCercaPista.Text = switch ($V) {
        'afegir' { 'Cerca per seu, població, adreça, edifici, sala, nom o IP...' }
        'installades' { 'Cerca entre les impressores instal·lades...' }
        default { "La cerca no s'aplica als controladors" }
    }
    if ($V -eq 'controladors' -and -not $script:EstatCtrl) { Pintar-Controladors $false }
    Pintar
}

<#
.SYNOPSIS
Marca la interfície com ocupada o disponible durant una operació llarga.
.PARAMETER Si
Cert mentre s'executa una acció que no s'ha d'interrompre des de la UI.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: canvia el cursor, barra de progrés i seleccionabilitat de files.
#>
function Posar-Ocupat([bool]$Si) {
    $script:Ocupat = $Si
    $Finestra.Cursor = $(if ($Si) { [System.Windows.Input.Cursors]::Wait } else { $null })
    $UI.pbProg.Visibility = $(if ($Si) { 'Visible' } else { 'Collapsed' })
    foreach ($f in $script:Files) { Actualitzar-Fila $f }
    foreach ($p in $script:FilesInst) { $p.Seleccionable = (-not $p.Sistema -and -not $Si) }
}

# --------------------------------------------------------------- diàlegs -----
<#
.SYNOPSIS
Demana confirmació modal abans d'una acció.
.PARAMETER Text
Pregunta i detalls que es mostraran.
.PARAMETER Titol
Títol de la finestra.
.OUTPUTS
System.Boolean. Cert si s'ha confirmat.
.NOTES
Efectes laterals: mostra un diàleg WPF modal.
#>
function Confirmar([string]$Text, [string]$Titol) {
    return ([System.Windows.MessageBox]::Show($Finestra, $Text, $Titol, 'YesNo', 'Question') -eq 'Yes')
}

<#
.SYNOPSIS
Demana un codi Sharp i el valida abans de retornar-lo.
.PARAMETER Titol
Títol del diàleg.
.PARAMETER Text
Explicació contextual.
.OUTPUTS
System.String. Codi vàlid, cadena buida si s'ha confirmat buit o null si es cancel·la.
.NOTES
Efectes laterals: mostra una finestra modal; carrega el codi ja desat com a valor inicial.
#>
function Demanar-Codi([string]$Titol, [string]$Text) {
    [xml]$x = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="480" SizeToContent="Height" WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        FontFamily="Segoe UI" FontSize="13" ShowInTaskbar="False">
  <StackPanel Margin="20,16">
    <TextBlock x:Name="tTitol" FontSize="18" FontWeight="SemiBold" Margin="0,0,0,10"/>
    <TextBlock x:Name="tText" TextWrapping="Wrap" Margin="0,0,0,12"/>
    <TextBlock Text="Codi d'usuari" FontWeight="SemiBold" Margin="0,0,0,4"/>
    <TextBox x:Name="tCodi" Height="34" FontSize="16" FontFamily="Consolas" VerticalContentAlignment="Center" Padding="8,0" MaxLength="32"/>
    <TextBlock x:Name="tPeu" TextWrapping="Wrap" Foreground="#616161" FontSize="12" Margin="0,8,0,0"/>
    <TextBlock x:Name="tErr" Foreground="#C50F1F" FontSize="12" Margin="0,6,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
      <Button x:Name="bCancel" Content="Cancel·la" Width="100" Height="32" IsCancel="True"/>
      <Button x:Name="bOk" Content="D'acord" Width="100" Height="32" Margin="8,0,0,0" IsDefault="True"
              Background="#1B3A6B" Foreground="White" BorderBrush="#1B3A6B"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
    $w.Owner = $Finestra
    $w.Title = 'Impressores CPNL'
    $w.FindName('tTitol').Text = $Titol
    $w.FindName('tText').Text = $Text
    $w.FindName('tPeu').Text = "Les Sharp es configuren amb ""Només retenir"" i ""Nom d'usuari"" = aquest codi. Es desa per a l'usuari $Usuari i es fa servir per a totes les seves Sharp."
    $tCodi = $w.FindName('tCodi')
    $tCodi.Text = (Llegir-CodiDesat)
    $script:CodiResultat = $null
    $w.FindName('bOk').Add_Click({
        $v = $tCodi.Text.Trim()
        if ($v -and $v -notmatch '^[\w.@-]{1,32}$') { $w.FindName('tErr').Text = 'Només lletres, números i . @ - _ (màxim 32).'; return }
        $script:CodiResultat = $v
        $w.DialogResult = $true
    })
    $w.Add_ContentRendered({ $tCodi.Focus(); $tCodi.SelectAll() })
    if ($w.ShowDialog()) { return $script:CodiResultat }
    return $null
}

# --------------------------------------------------------------- accions -----
<#
.SYNOPSIS
Valida la selecció, demana el codi Sharp si cal i instal·la les cues seleccionades.
.OUTPUTS
Cap.
.NOTES
Paràmetres: cap. Efectes laterals: pot modificar controladors, ports, cues i registre; mostra resultats a la interfície.
#>
function Accio-Installar {
    $sel = @($script:Files | Where-Object { $_.Sel -and $_.Seleccionable })
    if (-not $sel.Count) { return }
    $senseMarca = @($sel | Where-Object { -not (Marca-Efectiva $_) })
    if ($senseMarca.Count) { Avis ("Tria la marca de {0} abans d'instal·lar." -f (Pl $senseMarca.Count 'impressora' 'impressores')) $true; return }

    $ambCodi = @($Config.marques | Where-Object { $_.retencio } | ForEach-Object { $_.clau })
    if (-not (Llegir-CodiDesat) -and @($sel | Where-Object { $ambCodi -contains (Marca-Efectiva $_) }).Count) {
        $codi = Demanar-Codi 'Codi per a les Sharp' "Has seleccionat impressores Sharp. Escriu el codi d'usuari que fas servir per recollir els treballs retinguts (el pots deixar buit i posar-lo més tard)."
        if ($null -eq $codi) { return }
        if ($codi) { try { Desar-Codi $codi } catch { Avis $_.Exception.Message $true; return } }
    }

    Posar-Ocupat $true
    $ok = 0; $err = 0; $i = 0
    foreach ($f in $sel) {
        $i++
        $f.Estat = 'treball'; Actualitzar-Fila $f
        $UI.txtSel.Text = "Instal·lant $i de $($sel.Count)..."
        $UI.pbProg.Value = 100 * ($i - 1) / $sel.Count
        Pintar; Bombejar
        try {
            $f.Missatge = Installar-Impressora $f.Id (Marca-Efectiva $f)
            $f.Estat = 'ok'; $f.Sel = $false; $ok++
        } catch {
            $f.Missatge = $_.Exception.Message; $f.Estat = 'err'; $err++
            Escriure-Registre ("ERROR instal·lant {0}: {1}" -f $f.Id, $_.Exception.Message)
        }
    }
    $UI.pbProg.Value = 100
    Recarregar-Installades
    Posar-Ocupat $false
    Pintar
    if ($err) { Avis ("{0}{1}. Mira la columna Estat." -f $(if ($ok) { (Pl $ok 'instal·lada' 'instal·lades') + ', ' } else { '' }), (Pl $err 'error' 'errors')) $true }
    else { Avis ((Pl $ok 'impressora instal·lada' 'impressores instal·lades') + '.') }
    if ($err -and $script:EstatCtrl) { Pintar-Controladors $true }
}

<#
.SYNOPSIS
Confirma i elimina les cues locals seleccionades, informant dels errors per fila.
.PARAMETER Llista
Files d'impressores seleccionades.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: elimina cues/ports no utilitzats, actualitza les vistes i registra resultats.
#>
function Accio-Esborrar([object[]]$Llista) {
    if (-not $Llista.Count) { return }
    $noms = ($Llista | ForEach-Object { '  - ' + $_.Nom }) -join "`n"
    $text = "S'esborraran d'aquest equip:`n`n$noms`n`nTambé s'esborra el port TCP/IP si no el fa servir cap altra impressora. El controlador es manté."
    if (-not (Confirmar $text 'Esborrar impressores')) { return }
    Posar-Ocupat $true
    $ok = 0; $err = 0; $i = 0
    foreach ($p in $Llista) {
        $i++
        $UI.txtSelInst.Text = "Esborrant $i de $($Llista.Count)..."
        Pintar; Bombejar
        try { [void](Esborrar-Impressora $p.Nom); $ok++ }
        catch {
            $p.EstatMsg = $_.Exception.Message; $err++
            Escriure-Registre ("ERROR esborrant '{0}': {1}" -f $p.Nom, $_.Exception.Message)
        }
    }
    $errors = @{}; foreach ($p in $Llista) { if ($p.EstatMsg) { $errors[$p.Nom] = $p.EstatMsg } }
    Recarregar-Installades
    foreach ($p in $script:FilesInst) { if ($errors.ContainsKey($p.Nom)) { $p.EstatMsg = $errors[$p.Nom] } }
    foreach ($f in $script:Files) { if ($f.Estat -eq 'ok' -and -not $f.Installada) { $f.Estat = ''; Actualitzar-Fila $f } }
    Posar-Ocupat $false
    Pintar
    if ($err) { Avis ("{0} esborrades, {1}." -f $ok, (Pl $err 'error' 'errors')) $true }
    else { Avis ((Pl $ok 'impressora esborrada' 'impressores esborrades') + '.') }
}

<#
.SYNOPSIS
Confirma i aplica el controlador de model que GLPI indica per a una cua.
.PARAMETER P
Fila seleccionada de la vista local.
.OUTPUTS
Cap.
.NOTES
Efectes laterals: pot instal·lar o canviar un controlador; refresca la vista i el registre.
#>
function Accio-Corregir($P) {
    if (-not (Confirmar ("Canviar el controlador de ""{0}""?`n`nAra: {1}`nSegons el model de GLPI: {2}`n`nLa impressora es manté (nom i port); només canvia el controlador." -f $P.Nom, $P.Controlador, $P.Esperat) 'Canviar el controlador')) { return }
    Posar-Ocupat $true; Pintar; Bombejar
    try { $m = Corregir-Controlador $P.Nom; Avis $m }
    catch { Avis $_.Exception.Message $true; Escriure-Registre ("ERROR corregint '{0}': {1}" -f $P.Nom, $_.Exception.Message) }
    Recarregar-Installades
    Posar-Ocupat $false
    Pintar
}

<#
.SYNOPSIS
Demana un codi Sharp, el desa i l'aplica a les cues Sharp locals.
.OUTPUTS
Cap.
.NOTES
Paràmetres: cap. Efectes laterals: escriu al registre de l'usuari i a les preferències de les cues Sharp.
#>
function Accio-Codi {
    $codi = Demanar-Codi 'Codi de les Sharp' "Es desarà el codi i s'aplicarà a totes les Sharp instal·lades en aquest equip."
    if ($null -eq $codi) { return }
    Posar-Ocupat $true; Pintar; Bombejar
    try {
        Desar-Codi $codi
        $n = Configurar-TotesSharp $codi
        Escriure-Registre ("Codi Sharp desat per a {0}; aplicat a {1} impressores" -f $Usuari, $n)
        Avis ("Codi desat i aplicat a {0}." -f (Pl $n 'Sharp' 'Sharp'))
    } catch { Avis $_.Exception.Message $true }
    Posar-Ocupat $false
    Pintar
}

# ---------------------------------------------------------- esdeveniments ----
$UI.rbAfegir.Add_Checked({ Canviar-Vista 'afegir' })
$UI.rbInst.Add_Checked({ Canviar-Vista 'installades' })
$UI.rbCtrl.Add_Checked({ Canviar-Vista 'controladors' })

$UI.txtCerca.Add_TextChanged({
    if ($script:Vista -ne 'controladors') { $script:Cerca[$script:Vista] = $UI.txtCerca.Text }
    Pintar
})
$filterTextChanged = { Pintar-Ubicacions; Pintar }
$UI.txtTown.Add_TextChanged($filterTextChanged)
$UI.txtAddress.Add_TextChanged($filterTextChanged)
$UI.txtBuilding.Add_TextChanged($filterTextChanged)
$UI.txtRoom.Add_TextChanged($filterTextChanged)
$UI.txtCerca.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Escape') { $UI.txtCerca.Text = '' } })
$UI.btnNetejaCerca.Add_Click({ $UI.txtCerca.Text = ''; $UI.txtCerca.Focus() })

$UI.lbUbicacions.Add_SelectionChanged({
    $it = $UI.lbUbicacions.SelectedItem
    $script:Ubicacio = $(if ($it) { $it.Valor } else { '' })
    if ($script:Vista -ne 'afegir') { $UI.rbAfegir.IsChecked = $true } else { Pintar }
})
$UI.cbMarca.Add_SelectionChanged({ Pintar })
$UI.chkAmaga.Add_Click({ Pintar })
$UI.chkSenseIp.Add_Click({ Pintar-Ubicacions; Pintar })
$UI.chkSistema.Add_Click({ Pintar })

$UI.btnSelVisibles.Add_Click({
    $vis = @($script:VistaImp | ForEach-Object { $_ } | Where-Object { $_.Seleccionable })
    $totes = ($vis.Count -gt 0 -and @($vis | Where-Object { -not $_.Sel }).Count -eq 0)
    foreach ($f in $vis) { $f.Sel = -not $totes; Actualitzar-Fila $f }
    Pintar
})
$UI.btnDesmarca.Add_Click({ foreach ($f in $script:Files) { if ($f.Sel) { $f.Sel = $false; Actualitzar-Fila $f } }; Pintar })
$UI.btnInstallar.Add_Click({ Accio-Installar })
$UI.btnDesmarcaInst.Add_Click({ foreach ($p in $script:FilesInst) { $p.Sel = $false }; Pintar })
$UI.btnEsborrar.Add_Click({ Accio-Esborrar @($script:FilesInst | Where-Object { $_.Sel }) })
$UI.btnActualitza.Add_Click({ Recarregar-Installades; Pintar })
$UI.btnCodi.Add_Click({ Accio-Codi })
$UI.btnComprova.Add_Click({ Pintar-Controladors $true })

# Clics dins les graelles (caselles i botons de cada fila)
$GestorClic = [System.Windows.RoutedEventHandler]{
    param($s, $e)
    $o = $e.OriginalSource
    if (-not ($o -is [System.Windows.UIElement]) -or -not $o.Uid) { return }
    $ctx = $o.DataContext
    switch ($o.Uid) {
        'chk' {
            if ($script:Ocupat -or -not $ctx.Seleccionable) { return }
            $ctx.Sel = [bool]$o.IsChecked
            if ($ctx.PSObject.Properties['Dades']) { $ctx.Estat = ''; Actualitzar-Fila $ctx }
            Pintar
        }
        'selgrup' {
            if ($script:Ocupat) { return }
            $fs = @($script:VistaImp | ForEach-Object { $_ } | Where-Object { $_.Grup -eq [string]$o.Tag -and $_.Seleccionable })
            $totes = ($fs.Count -gt 0 -and @($fs | Where-Object { -not $_.Sel }).Count -eq 0)
            foreach ($f in $fs) { $f.Sel = -not $totes; Actualitzar-Fila $f }
            Pintar
        }
        'esborra' { if (-not $script:Ocupat) { Accio-Esborrar @($ctx) } }
        'corregeix' { if (-not $script:Ocupat) { Accio-Corregir $ctx } }
        'descarrega' { if ($o.Tag) { Start-Process ([string]$o.Tag) } }
    }
}
$ClicBoto = [System.Windows.Controls.Primitives.ButtonBase]::ClickEvent
$UI.dgImp.AddHandler($ClicBoto, $GestorClic)
$UI.dgInst.AddHandler($ClicBoto, $GestorClic)
$UI.icCtrl.AddHandler($ClicBoto, $GestorClic)

# Marca triada a mà (files on GLPI no indica el fabricant)
$UI.dgImp.AddHandler([System.Windows.Controls.Primitives.Selector]::SelectionChangedEvent, [System.Windows.Controls.SelectionChangedEventHandler]{
    param($s, $e)
    $cb = $e.OriginalSource
    if (-not ($cb -is [System.Windows.Controls.ComboBox]) -or $cb.Uid -ne 'marca') { return }
    $f = $cb.DataContext
    $v = [string]$cb.SelectedValue
    if (-not $f -or $f.MarcaTriada -eq $v) { return }
    $f.MarcaTriada = $v
    if ($v -and $f.Seleccionable) { $f.Sel = $true }
    Actualitzar-Fila $f
    $Finestra.Dispatcher.BeginInvoke([Action] { Pintar }) | Out-Null
})

# ================================================================== INICI ==
$UI.txtUsuari.Text = '{0}  ·  {1}' -f $env:COMPUTERNAME, $Usuari
$UI.txtUsuari.ToolTip = "Equip: $env:COMPUTERNAME`nUsuari: $Usuari`nAdministrador: $env:USERDOMAIN\$env:USERNAME"
$UI.txtInfoCtrl.Text = "Quan s'instal·la una impressora, es fa servir el controlador genèric de la marca si ja és a l'equip. " +
    "Si no hi és, es busca a la carpeta drivers\<MARCA> i s'instal·la. Els paquets han d'estar descomprimits (amb els fitxers .inf): " +
    "si el fabricant el dona en .exe o .zip, descomprimeix-lo amb 7-Zip dins la carpeta de la marca.`nCarpeta: $Controladors"

$llistaMarques = New-Object System.Collections.ArrayList
foreach ($m in $Config.marques) { [void]$llistaMarques.Add([pscustomobject]@{ clau = $m.clau; nom = $m.nom }) }
$Finestra.DataContext = [pscustomobject]@{ Marques = $llistaMarques }
$filtreMarques = New-Object System.Collections.ArrayList
[void]$filtreMarques.Add([pscustomobject]@{ clau = ''; nom = 'Totes les marques' })
$usades = @($script:Impressores | ForEach-Object { $_.marca } | Where-Object { $_ } | Select-Object -Unique)
foreach ($m in $llistaMarques) { if ($usades -contains $m.clau) { [void]$filtreMarques.Add($m) } }
$UI.cbMarca.ItemsSource = $filtreMarques
$UI.cbMarca.DisplayMemberPath = 'nom'
$UI.cbMarca.SelectedValuePath = 'clau'
$UI.cbMarca.SelectedIndex = 0

Recarregar-Installades
Crear-Files
Pintar-Ubicacions
Pintar

$Finestra.Add_ContentRendered({
    if ($script:ErrorGlpi) { Avis ("No s'han pogut llegir les impressores de GLPI: " + $script:ErrorGlpi) $true }
    $UI.txtCerca.Focus()
    Pintar-Controladors $false
})
$Finestra.Add_KeyDown({
    param($s, $e)
    if ($e.Key -eq 'Oem2' -or $e.Key -eq 'Divide') {
        if (-not ($UI.txtCerca.IsKeyboardFocusWithin)) { $UI.txtCerca.Focus(); $e.Handled = $true }
    }
})

Escriure-Registre ("Inici de sessió a {0}" -f $env:COMPUTERNAME)
[void]$Finestra.ShowDialog()
Escriure-Registre 'Fi de sessió'
