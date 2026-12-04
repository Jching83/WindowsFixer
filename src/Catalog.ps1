# WindowsFixer - catalog of removable apps and tweaks.
# Everything here is data. The engine (Engine.ps1) knows how to apply, test and undo each op.
#
# Op kinds:
#   Registry : @{ Path='HKCU:\...'; Name='Value'; Value=0; Kind='DWord' }   (Name '' = default value)
#   Service  : @{ Service='Name'; Start='Manual' | 'Disabled' }
#   Task     : @{ Task='\Folder\TaskName' }                                  (disabled)
#   Action   : @{ Action='Name' }                                            (one-way, cannot be undone)

function Reg([string]$Path, [string]$Name, $Value, [string]$Kind) {
    if (-not $Kind) { $Kind = if ($Value -is [string]) { 'String' } else { 'DWord' } }
    @{ Path = $Path; Name = $Name; Value = $Value; Kind = $Kind }
}
function Svc([string]$Name, [string]$Start = 'Manual') { @{ Service = $Name; Start = $Start } }
function Tsk([string]$Path) { @{ Task = $Path } }

$CDM  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$ADV  = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$SRCH = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'
$POL  = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows'
$UPOL = 'HKCU:\Software\Policies\Microsoft\Windows'

# ---------------------------------------------------------------------------------------------
# Apps. Pattern is matched with -like against the package Name.
# Rec = selected by "Select recommended". Only apps actually installed are shown.
# ---------------------------------------------------------------------------------------------
$Script:AppCatalog = @(
    # --- Microsoft bloat (safe to remove) ---
    @{ Pattern = 'Microsoft.BingNews';                        Name = 'Microsoft News';                  Rec = $true;  Desc = 'News feed app.' }
    @{ Pattern = 'Microsoft.BingWeather';                     Name = 'Weather';                         Rec = $true;  Desc = 'MSN Weather app.' }
    @{ Pattern = 'Microsoft.BingSearch';                      Name = 'Microsoft Bing';                  Rec = $true;  Desc = 'Bing web search integration app.' }
    @{ Pattern = 'Microsoft.BingFinance';                     Name = 'Money';                           Rec = $true;  Desc = 'MSN Money app.' }
    @{ Pattern = 'Microsoft.BingSports';                      Name = 'Sports';                          Rec = $true;  Desc = 'MSN Sports app.' }
    @{ Pattern = 'Microsoft.BingTravel';                      Name = 'Travel';                          Rec = $true;  Desc = 'MSN Travel app.' }
    @{ Pattern = 'Microsoft.BingFoodAndDrink';                Name = 'Food & Drink';                    Rec = $true;  Desc = 'MSN Food & Drink app.' }
    @{ Pattern = 'Microsoft.BingHealthAndFitness';            Name = 'Health & Fitness';                Rec = $true;  Desc = 'MSN Health & Fitness app.' }
    @{ Pattern = 'Microsoft.BingTranslator';                  Name = 'Translator';                      Rec = $true;  Desc = 'Bing Translator app.' }
    @{ Pattern = 'Microsoft.News';                            Name = 'News';                            Rec = $true;  Desc = 'News app.' }
    @{ Pattern = 'Microsoft.Getstarted';                      Name = 'Tips';                            Rec = $true;  Desc = 'Windows tips and "get started" app.' }
    @{ Pattern = 'Microsoft.MicrosoftSolitaireCollection';    Name = 'Solitaire Collection';            Rec = $true;  Desc = 'Ad-supported card games.' }
    @{ Pattern = 'Microsoft.MicrosoftOfficeHub';              Name = 'Microsoft 365 (Office hub)';      Rec = $true;  Desc = 'Launcher that advertises Microsoft 365. Does not remove installed Office apps.' }
    @{ Pattern = 'Microsoft.Office.OneNote';                  Name = 'OneNote for Windows 10';          Rec = $true;  Desc = 'Retired OneNote app (the desktop OneNote is separate).' }
    @{ Pattern = 'Microsoft.People';                          Name = 'People';                          Rec = $true;  Desc = 'Retired contacts app.' }
    @{ Pattern = 'microsoft.windowscommunicationsapps';       Name = 'Mail and Calendar (retired)';     Rec = $true;  Desc = 'Old Mail and Calendar apps, replaced by new Outlook.' }
    @{ Pattern = 'Microsoft.PowerAutomateDesktop';            Name = 'Power Automate';                  Rec = $true;  Desc = 'Desktop automation tool most people never use.' }
    @{ Pattern = 'Microsoft.Todos';                           Name = 'Microsoft To Do';                 Rec = $true;  Desc = 'Task list app.' }
    @{ Pattern = 'Microsoft.WindowsFeedbackHub';              Name = 'Feedback Hub';                    Rec = $true;  Desc = 'Send feedback to Microsoft. Keep it if you are a Windows Insider.' }
    @{ Pattern = 'Microsoft.WindowsMaps';                     Name = 'Maps';                            Rec = $true;  Desc = 'Offline maps app.' }
    @{ Pattern = 'Microsoft.ZuneVideo';                       Name = 'Movies & TV';                     Rec = $true;  Desc = 'Video store and player. Media Player plays videos too.' }
    @{ Pattern = 'Microsoft.Windows.DevHome';                 Name = 'Dev Home';                        Rec = $true;  Desc = 'Retired developer dashboard.' }
    @{ Pattern = 'Clipchamp.Clipchamp';                       Name = 'Clipchamp';                       Rec = $true;  Desc = 'Web-based video editor.' }
    @{ Pattern = 'Microsoft.549981C3F5F10';                   Name = 'Cortana';                         Rec = $true;  Desc = 'Retired voice assistant.' }
    @{ Pattern = 'Microsoft.MixedReality.Portal';             Name = 'Mixed Reality Portal';            Rec = $true;  Desc = 'Only needed for Windows Mixed Reality headsets.' }
    @{ Pattern = 'Microsoft.Microsoft3DViewer';               Name = '3D Viewer';                       Rec = $true;  Desc = '3D model viewer.' }
    @{ Pattern = 'Microsoft.MSPaint';                         Name = 'Paint 3D';                        Rec = $true;  Desc = 'Retired 3D paint app (classic Paint is separate).' }
    @{ Pattern = 'Microsoft.Print3D';                         Name = 'Print 3D';                        Rec = $true;  Desc = '3D printing app.' }
    @{ Pattern = 'Microsoft.SkypeApp';                        Name = 'Skype';                           Rec = $true;  Desc = 'Retired Skype app.' }
    @{ Pattern = 'MicrosoftTeams';                            Name = 'Teams (personal, old)';           Rec = $true;  Desc = 'Old consumer Teams chat app.' }
    @{ Pattern = 'Microsoft.MicrosoftJournal';                Name = 'Journal';                         Rec = $true;  Desc = 'Pen note-taking app.' }
    @{ Pattern = 'MicrosoftCorporationII.MicrosoftFamily';    Name = 'Microsoft Family';                Rec = $true;  Desc = 'Family Safety app (parental controls still work from the web).' }
    @{ Pattern = 'Microsoft.Wallet';                          Name = 'Wallet';                          Rec = $true;  Desc = 'Retired payments app.' }
    @{ Pattern = 'Microsoft.Messaging';                       Name = 'Messaging';                       Rec = $true;  Desc = 'Retired SMS app.' }
    @{ Pattern = 'Microsoft.OneConnect';                      Name = 'Mobile Plans';                    Rec = $true;  Desc = 'Buy mobile data plans.' }
    @{ Pattern = 'Microsoft.NetworkSpeedTest';                Name = 'Network Speed Test';              Rec = $true;  Desc = 'Bing speed test app.' }
    @{ Pattern = 'Microsoft.Whiteboard';                      Name = 'Whiteboard';                      Rec = $true;  Desc = 'Collaborative whiteboard.' }
    @{ Pattern = 'Microsoft.Copilot';                         Name = 'Copilot';                         Rec = $true;  Desc = 'Copilot AI chat app. Copilot still works in the browser.' }
    @{ Pattern = 'Microsoft.Edge.GameAssist';                 Name = 'Edge Game Assist';                Rec = $false; Desc = 'In-game browser overlay.' }

    # --- Useful to some people (not selected by default) ---
    @{ Pattern = 'Microsoft.GetHelp';                         Name = 'Get Help';                        Rec = $false; Desc = 'Windows troubleshooters run through this app. Keep it unless you never troubleshoot.' }
    @{ Pattern = 'Microsoft.YourPhone';                       Name = 'Phone Link';                      Rec = $false; Desc = 'Connects an Android phone or iPhone. Runs in the background.' }
    @{ Pattern = 'MicrosoftWindows.CrossDevice';              Name = 'Cross Device Experience Host';    Rec = $false; Desc = 'Background helper for Phone Link and phone features in Start/Explorer.' }
    @{ Pattern = 'Microsoft.OutlookForWindows';               Name = 'Outlook (new)';                   Rec = $false; Desc = 'The new default mail and calendar app.' }
    @{ Pattern = 'MSTeams';                                   Name = 'Microsoft Teams';                 Rec = $false; Desc = 'Teams for work or school.' }
    @{ Pattern = 'Microsoft.ZuneMusic';                       Name = 'Media Player';                    Rec = $false; Desc = 'Default music and video player.' }
    @{ Pattern = 'Microsoft.WindowsAlarms';                   Name = 'Clock';                           Rec = $false; Desc = 'Alarms, timers and Focus sessions.' }
    @{ Pattern = 'Microsoft.WindowsSoundRecorder';            Name = 'Sound Recorder';                  Rec = $false; Desc = 'Voice recorder.' }
    @{ Pattern = 'MicrosoftCorporationII.QuickAssist';        Name = 'Quick Assist';                    Rec = $false; Desc = 'Remote help tool. Also used by scammers - remove if you never use it.' }
    @{ Pattern = 'Microsoft.MicrosoftStickyNotes';            Name = 'Sticky Notes';                    Rec = $false; Desc = 'Desktop notes.' }
    @{ Pattern = 'Microsoft.WindowsCamera';                   Name = 'Camera';                          Rec = $false; Desc = 'Webcam app.' }
    @{ Pattern = 'Microsoft.Windows.Photos';                  Name = 'Photos';                          Rec = $false; Desc = 'Default image viewer. Remove only if you use another viewer.' }
    @{ Pattern = 'MicrosoftWindows.Client.WebExperience';     Name = 'Widgets';                         Rec = $false; Desc = 'News and weather board. Tip: the "Disable Widgets" tweak turns it off without removing it.' }
    @{ Pattern = 'Microsoft.GamingApp';                       Name = 'Xbox';                            Rec = $false; Desc = 'Xbox app / PC Game Pass. Needed for Game Pass games.' }
    @{ Pattern = 'Microsoft.XboxApp';                         Name = 'Xbox Console Companion';          Rec = $true;  Desc = 'Retired Xbox companion app.' }
    @{ Pattern = 'Microsoft.XboxGamingOverlay';               Name = 'Xbox Game Bar';                   Rec = $false; Desc = 'Win+G overlay, screen recording for games.' }
    @{ Pattern = 'Microsoft.XboxGameOverlay';                 Name = 'Xbox Game Overlay';               Rec = $false; Desc = 'Old Game Bar component.' }
    @{ Pattern = 'Microsoft.XboxSpeechToTextOverlay';         Name = 'Xbox Speech to Text';             Rec = $false; Desc = 'Game Bar accessibility component.' }
    @{ Pattern = 'Microsoft.Xbox.TCUI';                       Name = 'Xbox TCUI';                       Rec = $false; Desc = 'Xbox sign-in UI some games use.' }

    # --- Third-party preinstalls ---
    @{ Pattern = 'king.com.*';                                Name = 'King games (Candy Crush, ...)';   Rec = $true;  Desc = 'Preinstalled games.' }
    @{ Pattern = '*BubbleWitch*';                             Name = 'Bubble Witch';                    Rec = $true;  Desc = 'Preinstalled game.' }
    @{ Pattern = '*MarchofEmpires*';                          Name = 'March of Empires';                Rec = $true;  Desc = 'Preinstalled game.' }
    @{ Pattern = '*HiddenCity*';                              Name = 'Hidden City';                     Rec = $true;  Desc = 'Preinstalled game.' }
    @{ Pattern = '*RoyalRevolt*';                             Name = 'Royal Revolt';                    Rec = $true;  Desc = 'Preinstalled game.' }
    @{ Pattern = '*Asphalt*';                                 Name = 'Asphalt';                         Rec = $true;  Desc = 'Preinstalled game.' }
    @{ Pattern = '*AdobePhotoshopExpress*';                   Name = 'Photoshop Express';               Rec = $true;  Desc = 'Preinstalled trial.' }
    @{ Pattern = '*Duolingo*';                                Name = 'Duolingo';                        Rec = $true;  Desc = 'Preinstalled link.' }
    @{ Pattern = '*PandoraMediaInc*';                         Name = 'Pandora';                         Rec = $true;  Desc = 'Preinstalled link.' }
    @{ Pattern = '*SlingTV*';                                 Name = 'Sling TV';                        Rec = $true;  Desc = 'Preinstalled link.' }
    @{ Pattern = '*SpotifyAB.SpotifyMusic*';                  Name = 'Spotify';                         Rec = $false; Desc = 'Often preinstalled. Keep it if you installed it yourself.' }
    @{ Pattern = '*Disney*';                                  Name = 'Disney+';                         Rec = $false; Desc = 'Often preinstalled. Keep it if you use it.' }
    @{ Pattern = '*Netflix*';                                 Name = 'Netflix';                         Rec = $false; Desc = 'Often preinstalled. Keep it if you use it.' }
    @{ Pattern = '*AmazonVideo.PrimeVideo*';                  Name = 'Prime Video';                     Rec = $false; Desc = 'Often preinstalled. Keep it if you use it.' }
    @{ Pattern = '*Facebook*';                                Name = 'Facebook';                        Rec = $false; Desc = 'Often preinstalled. Keep it if you use it.' }
    @{ Pattern = '*Instagram*';                               Name = 'Instagram';                       Rec = $false; Desc = 'Often preinstalled. Keep it if you use it.' }
    @{ Pattern = '*TikTok*';                                  Name = 'TikTok';                          Rec = $false; Desc = 'Often preinstalled. Keep it if you use it.' }
    @{ Pattern = '*LinkedInforWindows*';                      Name = 'LinkedIn';                        Rec = $false; Desc = 'Often preinstalled. Keep it if you use it.' }
)

# Friendlier names for common apps that only appear under "Show all removable apps".
$Script:FriendlyAppNames = @{
    'Microsoft.Paint'               = 'Paint'
    'Microsoft.ScreenSketch'        = 'Snipping Tool (used by the Print Screen key)'
    'Microsoft.WindowsCalculator'   = 'Calculator'
    'Microsoft.VisualStudioCode'    = 'Visual Studio Code'
    'B9ECED6F.ArmouryCrate'         = 'ASUS Armoury Crate (fan, lighting and performance modes)'
    'Microsoft.MicrosoftPCManager'  = 'Microsoft PC Manager'
    'Microsoft.WindowsStickyNotes'  = 'Sticky Notes'
}

# Packages never shown in "show all" and never removed: removing these breaks Windows features.
$Script:ProtectedApps = @(
    'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp', 'Microsoft.DesktopAppInstaller',
    'Microsoft.Services.Store.Engagement', 'Microsoft.SecHealthUI', 'Microsoft.XboxIdentityProvider',
    'Microsoft.VCLibs*', 'Microsoft.NET.*', 'Microsoft.UI.Xaml*', 'Microsoft.WindowsAppRuntime*',
    'Microsoft.WinAppRuntime*', 'MicrosoftCorporationII.WinAppRuntime*', 'Microsoft.WidgetsPlatformRuntime',
    'Microsoft.ApplicationCompatibilityEnhancements', 'Microsoft.StartExperiencesApp',
    'Microsoft.AAD.BrokerPlugin', 'Microsoft.AccountsControl', 'Microsoft.LockApp', 'Microsoft.Win32WebViewHost',
    'Microsoft.Windows.*', 'MicrosoftWindows.*', 'Windows.*', 'windows.*', 'Microsoft.MicrosoftEdge*',
    'Microsoft.WindowsTerminal', 'Microsoft.WindowsNotepad', 'Microsoft.OneDriveSync',
    '*VideoExtension*', '*ImageExtension*', '*VideoExtensions', 'Microsoft.WebMediaExtensions',
    'Microsoft.HEVCVideoExtension', 'Microsoft.RawImageExtension',
    'MicrosoftCorporationII.WindowsSubsystemForLinux', '*AmbientHAL*', 'Microsoft.WindowsSubsystemForLinux',
    'NVIDIACorp.*', '*Realtek*', '*Dolby*', 'DTSInc.*', 'AppUp.Intel*', '*IntelGraphics*',
    'AdvancedMicroDevicesInc*', '*Synaptics*', '*ELANMicroelectronics*', '*WavesAudio*'
)

# ---------------------------------------------------------------------------------------------
# Tweaks. Tab decides where it shows; Group is the heading within the tab.
# Risk: Safe | Caution. Rec = picked by "Select recommended". Explorer = needs Explorer restart.
# ---------------------------------------------------------------------------------------------
$Script:Tweaks = @(
    # ======================= PRIVACY =======================
    @{ Id = 'telemetry'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $true
       Title = 'Minimize diagnostic data'
       Desc  = 'Sets diagnostic data to the lowest level your edition allows and stops the Connected User Experiences (telemetry) service. Not recommended on Windows Insider builds.'
       Ops   = @(
            Reg "$POL\DataCollection" 'AllowTelemetry' 0
            Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\DataCollection' 'AllowTelemetry' 0
            Reg "$POL\DataCollection" 'DoNotShowFeedbackNotifications' 1
            Reg "$POL\DataCollection" 'AllowDeviceNameInTelemetry' 0
            Svc 'DiagTrack' 'Disabled'
       ) }
    @{ Id = 'telemetry-tasks'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $true
       Title = 'Disable telemetry scheduled tasks'
       Desc  = 'Turns off background tasks that collect compatibility and usage data (Compatibility Appraiser, CEIP, disk diagnostics).'
       Ops   = @(
            Tsk '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser'
            Tsk '\Microsoft\Windows\Application Experience\Microsoft Compatibility Appraiser Exp'
            Tsk '\Microsoft\Windows\Application Experience\ProgramDataUpdater'
            Tsk '\Microsoft\Windows\Application Experience\MareBackup'
            Tsk '\Microsoft\Windows\Customer Experience Improvement Program\Consolidator'
            Tsk '\Microsoft\Windows\Customer Experience Improvement Program\UsbCeip'
            Tsk '\Microsoft\Windows\Autochk\Proxy'
            Tsk '\Microsoft\Windows\DiskDiagnostic\Microsoft-Windows-DiskDiagnosticDataCollector'
       ) }
    @{ Id = 'feedback'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $true
       Title = 'Stop feedback requests'
       Desc  = 'Windows will no longer pop up "How likely are you to recommend..." surveys.'
       Ops   = @(
            Reg 'HKCU:\Software\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod' 0
            Reg 'HKCU:\Software\Microsoft\Siuf\Rules' 'PeriodInNanoSeconds' 0
            Tsk '\Microsoft\Windows\Feedback\Siuf\DmClient'
            Tsk '\Microsoft\Windows\Feedback\Siuf\DmClientOnScenarioDownload'
       ) }
    @{ Id = 'tailored'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $true
       Title = 'Disable tailored experiences'
       Desc  = 'Stops Microsoft using your diagnostic data to show personalized tips and offers.'
       Ops   = @(
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0
            Reg "$UPOL\CloudContent" 'DisableTailoredExperiencesWithDiagnosticData' 1
       ) }
    @{ Id = 'adid'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $true
       Title = 'Disable advertising ID'
       Desc  = 'Apps can no longer use your advertising ID to show targeted ads.'
       Ops   = @(
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0
            Reg "$POL\AdvertisingInfo" 'DisabledByGroupPolicy' 1
       ) }
    @{ Id = 'activity'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $true
       Title = 'Disable activity history'
       Desc  = 'Windows stops recording and uploading the apps and files you use.'
       Ops   = @(
            Reg "$POL\System" 'EnableActivityFeed' 0
            Reg "$POL\System" 'PublishUserActivities' 0
            Reg "$POL\System" 'UploadUserActivities' 0
       ) }
    @{ Id = 'inking'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $true
       Title = 'Disable typing & inking data collection'
       Desc  = 'Stops sending typing and handwriting samples to improve recognition.'
       Ops   = @(
            Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection' 1
            Reg 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' 1
            Reg 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestContacts' 0
            Reg 'HKCU:\Software\Microsoft\Input\TIPC' 'Enabled' 0
       ) }
    @{ Id = 'langlist'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $true
       Title = 'Hide language list from websites'
       Desc  = 'Websites can no longer read your list of installed languages to fingerprint you.'
       Ops   = @( Reg 'HKCU:\Control Panel\International\User Profile' 'HttpAcceptLanguageOptOut' 1 ) }
    @{ Id = 'wer'; Tab = 'Privacy'; Group = 'Telemetry & data collection'; Risk = 'Safe'; Rec = $false
       Title = 'Disable Windows Error Reporting'
       Desc  = 'Crash reports are no longer sent to Microsoft. You also will not get "a solution is available" messages.'
       Ops   = @(
            Reg 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting' 'Disabled' 1
            Tsk '\Microsoft\Windows\Windows Error Reporting\QueueReporting'
       ) }

    @{ Id = 'suggested-apps'; Tab = 'Privacy'; Group = 'Ads & suggestions'; Risk = 'Safe'; Rec = $true
       Title = 'Block sponsored apps and silent installs'
       Desc  = 'Stops Windows from quietly installing promoted apps (games, streaming apps) and suggesting apps in Start.'
       Ops   = @(
            Reg $CDM 'SilentInstalledAppsEnabled' 0
            Reg $CDM 'PreInstalledAppsEnabled' 0
            Reg $CDM 'PreInstalledAppsEverEnabled' 0
            Reg $CDM 'OemPreInstalledAppsEnabled' 0
            Reg $CDM 'SystemPaneSuggestionsEnabled' 0
            Reg $CDM 'SubscribedContent-338388Enabled' 0
            Reg "$POL\CloudContent" 'DisableWindowsConsumerFeatures' 1
            Reg "$POL\CloudContent" 'DisableCloudOptimizedContent' 1
       ) }
    @{ Id = 'tips'; Tab = 'Privacy'; Group = 'Ads & suggestions'; Risk = 'Safe'; Rec = $true
       Title = 'Turn off tips, suggestions and "finish setup" nags'
       Desc  = 'Removes suggested content in Settings, tip notifications, the welcome experience after updates and "Let''s finish setting up your device".'
       Ops   = @(
            Reg $CDM 'SoftLandingEnabled' 0
            Reg $CDM 'SubscribedContent-338389Enabled' 0
            Reg $CDM 'SubscribedContent-338393Enabled' 0
            Reg $CDM 'SubscribedContent-353694Enabled' 0
            Reg $CDM 'SubscribedContent-353696Enabled' 0
            Reg $CDM 'SubscribedContent-310093Enabled' 0
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested' 'Enabled' 0
       ) }
    @{ Id = 'lockscreen-tips'; Tab = 'Privacy'; Group = 'Ads & suggestions'; Risk = 'Safe'; Rec = $true
       Title = 'Remove fun facts and tips from the lock screen'
       Desc  = 'Keeps your lock screen picture but removes the text overlays and ads.'
       Ops   = @(
            Reg $CDM 'RotatingLockScreenOverlayEnabled' 0
            Reg $CDM 'SubscribedContent-338387Enabled' 0
       ) }
    @{ Id = 'explorer-ads'; Tab = 'Privacy'; Group = 'Ads & suggestions'; Risk = 'Safe'; Rec = $true; Explorer = $true
       Title = 'Hide OneDrive / Microsoft 365 ads in File Explorer'
       Desc  = 'Hides sync provider notifications shown at the top of File Explorer.'
       Ops   = @( Reg $ADV 'ShowSyncProviderNotifications' 0 ) }

    @{ Id = 'copilot'; Tab = 'Privacy'; Group = 'Copilot & AI'; Risk = 'Safe'; Rec = $true; Explorer = $true
       Title = 'Turn off Windows Copilot'
       Desc  = 'Disables the built-in Copilot integration and hides its taskbar button. To remove the Copilot app itself, select it on the Apps page.'
       Ops   = @(
            Reg "$UPOL\WindowsCopilot" 'TurnOffWindowsCopilot' 1
            Reg "$POL\WindowsCopilot" 'TurnOffWindowsCopilot' 1
            Reg $ADV 'ShowCopilotButton' 0
       ) }
    @{ Id = 'recall'; Tab = 'Privacy'; Group = 'Copilot & AI'; Risk = 'Safe'; Rec = $true; Requires = 'Recall'
       Title = 'Disable Recall and Click to Do'
       Desc  = 'Prevents Windows from taking snapshots of your screen (Recall) and turns off Click to Do. Only matters on Copilot+ PCs.'
       Ops   = @(
            Reg "$POL\WindowsAI" 'DisableAIDataAnalysis' 1
            Reg "$POL\WindowsAI" 'AllowRecallEnablement' 0
            Reg "$POL\WindowsAI" 'DisableClickToDo' 1
            Reg "$UPOL\WindowsAI" 'DisableAIDataAnalysis' 1
            Reg "$UPOL\WindowsAI" 'DisableClickToDo' 1
       ) }

    # ======================= SIMPLIFY =======================
    @{ Id = 'start-web'; Tab = 'Simplify'; Group = 'Start menu & search'; Risk = 'Safe'; Rec = $true; Explorer = $true
       Title = 'Remove Bing web results from Start search'
       Desc  = 'Start search only shows your apps, files and settings. Also removes "search highlights" doodles.'
       Ops   = @(
            Reg "$UPOL\Explorer" 'DisableSearchBoxSuggestions' 1
            Reg $SRCH 'BingSearchEnabled' 0
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' 0
            Reg "$POL\Windows Search" 'EnableDynamicContentInWSB' 0
            Reg "$POL\Windows Search" 'ConnectedSearchUseWeb' 0
       ) }
    @{ Id = 'start-iris'; Tab = 'Simplify'; Group = 'Start menu & search'; Risk = 'Safe'; Rec = $true; Explorer = $true; MinBuild = 22000
       Title = 'Hide app recommendations and promotions in Start'
       Desc  = 'Removes "recommended" tips, promoted apps and account nags (e.g. "back up your PC") from Start.'
       Ops   = @(
            Reg $ADV 'Start_IrisRecommendations' 0
            Reg $ADV 'Start_AccountNotifications' 0
       ) }
    @{ Id = 'start-recentapps'; Tab = 'Simplify'; Group = 'Start menu & search'; Risk = 'Safe'; Rec = $false; Explorer = $true
       Title = 'Hide recently added apps in Start'
       Desc  = 'Newly installed apps no longer show up at the top of Start.'
       Ops   = @( Reg "$POL\Explorer" 'HideRecentlyAddedApps' 1 ) }
    @{ Id = 'start-mostused'; Tab = 'Simplify'; Group = 'Start menu & search'; Risk = 'Safe'; Rec = $false; Explorer = $true
       Title = 'Hide most used apps in Start'
       Desc  = 'Windows stops tracking which apps you launch most.'
       Ops   = @( Reg $ADV 'Start_TrackProgs' 0 ) }
    @{ Id = 'start-recentfiles'; Tab = 'Simplify'; Group = 'Start menu & search'; Risk = 'Caution'; Rec = $false; Explorer = $true
       Title = 'Hide recent files in Start'
       Desc  = 'Removes recent files from Start. Note: this also empties the recent-file lists when you right-click taskbar icons.'
       Ops   = @( Reg $ADV 'Start_TrackDocs' 0 ) }
    @{ Id = 'start-morepins'; Tab = 'Simplify'; Group = 'Start menu & search'; Risk = 'Safe'; Rec = $false; Explorer = $true; MinBuild = 22621
       Title = 'Show more pins in Start'
       Desc  = 'Uses the "More pins" layout so your apps get more room than recommendations.'
       Ops   = @( Reg $ADV 'Start_Layout' 1 ) }

    @{ Id = 'tb-search'; Tab = 'Simplify'; Group = 'Taskbar'; Risk = 'Safe'; Rec = $true; Explorer = $true; SettingsUri = 'ms-settings:taskbar'
       Title = 'Shrink the search box to an icon'
       Desc  = 'Replaces the wide taskbar search box with a small search icon. Set by policy, because Windows resets the normal setting.'
       Ops   = @(
            Reg "$POL\Windows Search" 'SearchOnTaskbarMode' 1
            (Reg $SRCH 'SearchboxTaskbarMode' 1) + @{ BestEffort = $true }
       ) }
    @{ Id = 'tb-taskview'; Tab = 'Simplify'; Group = 'Taskbar'; Risk = 'Safe'; Rec = $true; Explorer = $true
       Title = 'Hide the Task View button'
       Desc  = 'Win+Tab still opens Task View and virtual desktops.'
       Ops   = @( Reg $ADV 'ShowTaskViewButton' 0 ) }
    @{ Id = 'tb-feeds'; Tab = 'Simplify'; Group = 'Taskbar'; Risk = 'Safe'; Rec = $true; Explorer = $true; MaxBuild = 21999
       Title = 'Disable News and interests'
       Desc  = 'Removes the weather and news button from the Windows 10 taskbar and stops its background process.'
       Ops   = @( Reg "$POL\Windows Feeds" 'EnableFeeds' 0 ) }
    @{ Id = 'tb-cortana'; Tab = 'Simplify'; Group = 'Taskbar'; Risk = 'Safe'; Rec = $true; Explorer = $true; MaxBuild = 21999
       Title = 'Hide the Cortana button'
       Desc  = 'Removes the Cortana button from the Windows 10 taskbar.'
       Ops   = @( Reg $ADV 'ShowCortanaButton' 0 ) }
    @{ Id = 'tb-widgets'; Tab = 'Simplify'; Group = 'Taskbar'; Risk = 'Safe'; Rec = $true; Explorer = $true; MinBuild = 22000; SettingsUri = 'ms-settings:taskbar'
       Title = 'Disable Widgets (news & weather board)'
       Desc  = 'Removes the Widgets button and stops the widgets background process. Newer Windows builds protect this setting; if it is blocked, use "Open Settings" or remove the Widgets app on the Apps page.'
       Ops   = @( Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0 ) }
    @{ Id = 'tb-left'; Tab = 'Simplify'; Group = 'Taskbar'; Risk = 'Safe'; Rec = $false; Explorer = $true; MinBuild = 22000
       Title = 'Align taskbar icons to the left'
       Desc  = 'Classic left-aligned taskbar with Start in the corner.'
       Ops   = @( Reg $ADV 'TaskbarAl' 0 ) }
    @{ Id = 'tb-endtask'; Tab = 'Simplify'; Group = 'Taskbar'; Risk = 'Safe'; Rec = $false; Explorer = $true; MinBuild = 22631
       Title = 'Add "End task" to taskbar right-click'
       Desc  = 'Lets you force-close a frozen app straight from the taskbar.'
       Ops   = @( Reg "$ADV\TaskbarDeveloperSettings" 'TaskbarEndTask' 1 ) }

    @{ Id = 'exp-ext'; Tab = 'Simplify'; Group = 'File Explorer & desktop'; Risk = 'Safe'; Rec = $true; Explorer = $true
       Title = 'Show file extensions'
       Desc  = 'Shows ".exe", ".pdf" etc. so disguised files like "invoice.pdf.exe" are easy to spot.'
       Ops   = @( Reg $ADV 'HideFileExt' 0 ) }
    @{ Id = 'exp-classicmenu'; Tab = 'Simplify'; Group = 'File Explorer & desktop'; Risk = 'Safe'; Rec = $false; Explorer = $true; MinBuild = 22000
       Title = 'Use the classic right-click menu'
       Desc  = 'Shows the full context menu straight away instead of hiding items behind "Show more options".'
       Ops   = @( (Reg 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32' '' '' 'String') + @{ ResetDeletesKey = $true } ) }
    @{ Id = 'exp-thispc'; Tab = 'Simplify'; Group = 'File Explorer & desktop'; Risk = 'Safe'; Rec = $false; Explorer = $true
       Title = 'Open File Explorer to "This PC"'
       Desc  = 'Starts in This PC (your drives) instead of Home.'
       Ops   = @( Reg $ADV 'LaunchTo' 1 ) }
    @{ Id = 'exp-gallery'; Tab = 'Simplify'; Group = 'File Explorer & desktop'; Risk = 'Safe'; Rec = $false; Explorer = $true; MinBuild = 22621
       Title = 'Hide Gallery in File Explorer'
       Desc  = 'Removes the Gallery entry from the navigation pane.'
       Ops   = @( (Reg 'HKCU:\Software\Classes\CLSID\{e88865ea-0e1c-4e20-9aa6-edcd0212c87c}' 'System.IsPinnedToNameSpaceTree' 0) + @{ ResetDeletesKey = $true } ) }
    @{ Id = 'exp-quickaccess'; Tab = 'Simplify'; Group = 'File Explorer & desktop'; Risk = 'Safe'; Rec = $false; Explorer = $true
       Title = 'Stop showing recent and frequent files in Home'
       Desc  = 'File Explorer Home stops listing files and folders you opened recently.'
       Ops   = @(
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' 'ShowRecent' 0
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer' 'ShowFrequent' 0
       ) }
    @{ Id = 'desk-spotlight'; Tab = 'Simplify'; Group = 'File Explorer & desktop'; Risk = 'Safe'; Rec = $false; Explorer = $true; MinBuild = 22621
       Title = 'Hide "Learn about this picture" desktop icon'
       Desc  = 'Removes the Windows Spotlight icon from the desktop.'
       Ops   = @( Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\NewStartPanel' '{2cc5ca98-6485-489a-920e-b3e88a6ccce3}' 1 ) }

    # ======================= PERFORMANCE =======================
    @{ Id = 'edge-bg'; Tab = 'Performance'; Group = 'Background activity'; Risk = 'Safe'; Rec = $true
       Title = 'Stop Microsoft Edge running in the background'
       Desc  = 'Turns off Edge Startup Boost and background mode, so Edge only runs when you open it. Edge may then show "managed by your organization" - that is normal.'
       Ops   = @(
            Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'StartupBoostEnabled' 0
            Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'BackgroundModeEnabled' 0
       ) }
    @{ Id = 'delivery-opt'; Tab = 'Performance'; Group = 'Background activity'; Risk = 'Safe'; Rec = $true
       Title = 'Stop sharing updates with other PCs'
       Desc  = 'Delivery Optimization will download updates directly from Microsoft only, instead of also uploading them to other PCs.'
       Ops   = @( Reg "$POL\DeliveryOptimization" 'DODownloadMode' 0 ) }
    @{ Id = 'gamedvr'; Tab = 'Performance'; Group = 'Background activity'; Risk = 'Safe'; Rec = $false
       Title = 'Disable Game DVR background recording'
       Desc  = 'Stops Game Bar from recording gameplay in the background. Game Bar itself still opens with Win+G.'
       Ops   = @(
            Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
       ) }
    @{ Id = 'bg-apps'; Tab = 'Performance'; Group = 'Background activity'; Risk = 'Caution'; Rec = $false
       Title = 'Stop Store apps from running in the background'
       Desc  = 'Saves memory and battery, but Store apps (Phone Link, WhatsApp, Teams...) will not show notifications while closed.'
       Ops   = @(
            Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
            Reg $SRCH 'BackgroundAppGlobalToggle' 0
       ) }

    @{ Id = 'svc-maps'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Safe'; Rec = $true
       Title = 'Downloaded Maps Manager'
       Desc  = 'Only used by the Maps app. Set to start on demand.'
       Ops   = @( Svc 'MapsBroker' ) }
    @{ Id = 'svc-ai'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Safe'; Rec = $true
       Title = 'Windows AI Fabric service'
       Desc  = 'Supports on-device AI features. Set to start on demand instead of at every boot.'
       Ops   = @( Svc 'WSAIFabricSvc' ) }
    @{ Id = 'svc-inventory'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Safe'; Rec = $true
       Title = 'Inventory and Compatibility Appraisal'
       Desc  = 'Collects app inventory for telemetry and upgrade checks. Set to start on demand.'
       Ops   = @( Svc 'InventorySvc' ) }
    @{ Id = 'svc-whe'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Safe'; Rec = $true
       Title = 'Windows Health and Optimized Experiences'
       Desc  = 'Background "experience" service. Set to start on demand.'
       Ops   = @( Svc 'whesvc' ) }
    @{ Id = 'svc-trkwks'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Safe'; Rec = $true
       Title = 'Distributed Link Tracking Client'
       Desc  = 'Tracks shortcuts to files on network (NTFS) shares. Set to start on demand.'
       Ops   = @( Svc 'TrkWks' ) }
    @{ Id = 'svc-pca'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Safe'; Rec = $true
       Title = 'Program Compatibility Assistant'
       Desc  = 'Watches old programs for compatibility problems. Set to start on demand.'
       Ops   = @( Svc 'PcaSvc' ) }
    @{ Id = 'svc-edgeupdate'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Safe'; Rec = $true
       Title = 'Microsoft Edge Update'
       Desc  = 'Edge still updates through its scheduled task and when you open it. Set to start on demand.'
       Ops   = @( Svc 'edgeupdate' ) }
    @{ Id = 'svc-spooler'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Caution'; Rec = $false
       Title = 'Print Spooler'
       Desc  = 'Only if you never print or use "Print to PDF". Printing will not work until this is undone.'
       Ops   = @( Svc 'Spooler' ) }
    @{ Id = 'svc-search'; Tab = 'Performance'; Group = 'Services (start only when needed)'; Risk = 'Caution'; Rec = $false
       Title = 'Windows Search indexing'
       Desc  = 'Reduces disk and CPU use, but searching files in Start and File Explorer becomes slow and Outlook search may break.'
       Ops   = @( Svc 'WSearch' ) }

    # ======================= APPS (extra) =======================
    @{ Id = 'onedrive'; Tab = 'Apps'; Group = 'Other built-in programs'; Risk = 'Caution'; Rec = $false
       Title = 'Uninstall OneDrive'
       Desc  = 'Removes the OneDrive program. Your files stay in your user folder and online. Cannot be undone here - reinstall from onedrive.com if needed.'
       Ops   = @( @{ Action = 'UninstallOneDrive' } ) }
)

# Windows default start type of each service above (used by "Reset to default" when no backup exists).
$Script:ServiceDefaults = @{
    DiagTrack = 'auto'; MapsBroker = 'delayed-auto'; WSAIFabricSvc = 'auto'; InventorySvc = 'auto'; whesvc = 'auto'
    TrkWks = 'auto'; PcaSvc = 'auto'; edgeupdate = 'delayed-auto'; Spooler = 'auto'; WSearch = 'delayed-auto'
}

# ---------------------------------------------------------------------------------------------
# Presets. Recommended = every item marked Rec. Minimal and Aggressive are defined here.
# ---------------------------------------------------------------------------------------------
$Script:Presets = [ordered]@{
    Minimal = @{
        Title = 'Minimal'; Desc = 'Ads, nags and preinstalled junk only. Changes nothing else.'
        Tweaks = @('feedback', 'tailored', 'adid', 'suggested-apps', 'tips', 'lockscreen-tips', 'explorer-ads', 'start-web', 'start-iris', 'edge-bg')
        Apps = @('king.com.*', '*BubbleWitch*', '*MarchofEmpires*', '*HiddenCity*', '*RoyalRevolt*', '*Asphalt*', '*AdobePhotoshopExpress*',
                 '*Duolingo*', '*PandoraMediaInc*', '*SlingTV*', 'Microsoft.MicrosoftSolitaireCollection', 'Microsoft.MicrosoftOfficeHub',
                 'Microsoft.BingNews', 'Microsoft.BingFinance', 'Microsoft.BingSports', 'Microsoft.BingTravel', 'Microsoft.BingFoodAndDrink',
                 'Microsoft.BingHealthAndFitness', 'Microsoft.Getstarted', 'Microsoft.OneConnect', 'Microsoft.Messaging', 'Microsoft.Wallet',
                 'Microsoft.Print3D', 'Microsoft.Microsoft3DViewer', 'Microsoft.MixedReality.Portal', 'Microsoft.549981C3F5F10')
    }
    Recommended = @{ Title = 'Recommended'; Desc = 'Everything marked Recommended. Safe for almost everyone.' }
    Aggressive = @{
        Title = 'Aggressive'; Desc = 'Recommended plus extra privacy, background and app removals. Still nothing that breaks Windows.'
        ExtraTweaks = @('wer', 'gamedvr', 'bg-apps', 'start-recentapps', 'start-mostused', 'exp-quickaccess', 'desk-spotlight', 'tb-endtask')
        ExtraApps = @('Microsoft.YourPhone', 'MicrosoftWindows.CrossDevice', 'Microsoft.WindowsSoundRecorder', 'MicrosoftCorporationII.QuickAssist',
                      'Microsoft.XboxSpeechToTextOverlay', 'Microsoft.XboxGameOverlay', 'Microsoft.Edge.GameAssist', 'MicrosoftWindows.Client.WebExperience')
    }
}

# ---------------------------------------------------------------------------------------------
# Disk cleanup. Paths may use %ENV% variables. Only the folder contents are deleted, never the folder.
# MinAgeHours keeps recent files (protects running installers). Filter limits the top level.
# ---------------------------------------------------------------------------------------------
$Script:CleanupTargets = @(
    @{ Id = 'user-temp'; Title = 'Your temporary files'; Risk = 'Safe'; Rec = $true; MinAgeHours = 24; Paths = @('%TEMP%')
       Desc = 'Leftovers from installers and apps. Files changed in the last 24 hours are kept, so running programs are not affected.' }
    @{ Id = 'win-temp'; Title = 'Windows temporary files'; Risk = 'Safe'; Rec = $true; MinAgeHours = 24; Paths = @('%SystemRoot%\Temp')
       Desc = 'The system-wide temp folder. Files from the last 24 hours are kept.' }
    @{ Id = 'wu-cache'; Title = 'Windows Update downloads'; Risk = 'Safe'; Rec = $true; Paths = @('%SystemRoot%\SoftwareDistribution\Download'); StopServices = @('wuauserv', 'bits')
       Desc = 'Update files that are already installed. Windows downloads anything it still needs again. Do not run this while an update is installing.' }
    @{ Id = 'do-cache'; Title = 'Delivery Optimization cache'; Risk = 'Safe'; Rec = $true; Special = 'DOCache'
       Paths = @('%SystemRoot%\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache')
       Desc = 'Pieces of updates kept to share with other PCs.' }
    @{ Id = 'crash'; Title = 'Error reports and crash dumps'; Risk = 'Safe'; Rec = $true
       Paths = @('%ProgramData%\Microsoft\Windows\WER\ReportArchive', '%ProgramData%\Microsoft\Windows\WER\ReportQueue', '%SystemRoot%\Minidump', '%LOCALAPPDATA%\CrashDumps')
       Desc = 'Old crash information. Only useful if support asked you for it.' }
    @{ Id = 'thumbs'; Title = 'Thumbnail cache'; Risk = 'Safe'; Rec = $false; Paths = @('%LOCALAPPDATA%\Microsoft\Windows\Explorer'); Filter = 'thumbcache_*.db'
       Desc = 'Picture previews in File Explorer. Rebuilt automatically; folders full of photos load a little slower once.' }
    @{ Id = 'shader'; Title = 'Graphics shader caches'; Risk = 'Safe'; Rec = $false
       Paths = @('%LOCALAPPDATA%\D3DSCache', '%LOCALAPPDATA%\NVIDIA\DXCache', '%LOCALAPPDATA%\NVIDIA\GLCache', '%LOCALAPPDATA%\AMD\DxCache', '%LOCALAPPDATA%\AMD\DxcCache')
       Desc = 'Games rebuild these. The first launch of each game may stutter briefly afterwards.' }
    @{ Id = 'recycle'; Title = 'Empty the Recycle Bin'; Risk = 'Caution'; Rec = $false; Special = 'Recycle'
       Desc = 'Permanently deletes everything in the Recycle Bin on all drives.' }
    @{ Id = 'dism'; Title = 'Remove old Windows component versions'; Risk = 'Caution'; Rec = $false; Special = 'DISM'
       Desc = 'Runs the DISM component cleanup. Takes 5-15 minutes. Afterwards, installed updates can no longer be uninstalled.' }
)

Remove-Item Function:\Reg, Function:\Svc, Function:\Tsk -ErrorAction SilentlyContinue
