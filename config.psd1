@{
    SOFT                = @(
        '7zip.7zip'
        'Google.Chrome'
        'Greenshot.Greenshot'
        'REALiX.HWiNFO'
        'Python.Python.3.14'
        'Microsoft.VisualStudioCode'
        'Microsoft.PowerShell'
        'Discord.Discord'
        'TIDALMusicAS.TIDAL'
        'voidtools.Everything'
        'clsid2.mpc-hc'
        'yt-dlp.yt-dlp'
        'voidtools.Everything'
    )
    SOFT_BENCHMARK_ONLY = @(
        '7zip.7zip'
        'REALiX.HWiNFO'
        'OCBase.OCCT.Personal'
        'CrystalDewWorld.CrystalDiskInfo'
    )

    WORK_SOFT           = @(
        'Schniz.fnm'
        'Notion.Notion'
        'OpenVPNTechnologies.OpenVPNConnect'
        'Postman.Postman'
        'DBeaver.DBeaver.Community'
    )

    TRASH               = @("Bing"
        "Spotify"
        "clipchamp"
        "onedrive"
        "xbox"
        "YourPhone"
        "outlook"
        "office"
        "teams"
        "DevHome"
        "Game"
        "GetHelp"
        "Notes"
        "Solitaire"
        "LinkedIn"
        "WhatsApp"
        "Adobe.*Express"
        "Copilot"
        "FeedbackHub"
        "Getstarted"
        "Skype"
        "MicrosoftFamily"
        "communicationsapps"
        "WindowsMaps"
        "ZuneVideo"
        "M365Companions"
        "PCManager"
        "Facebook"
        "TikTok"
        "Netflix"
        "PrimeVideo"
        "Disney"
        "king\.com"
    )

    # Desktop programs, exact key names under ...\CurrentVersion\Uninstall in the registry (TRASH only matches Store apps)
    TRASH_PROGRAMS      = @(
        'OneDriveSetup.exe'
        'Spotify'
    )

    BENCHMARK_TRASH     = @(
        'QuickAssist'
        'Gaming'
        'ScreenSketch'
        'Todos'
        'Camera'
        'Photos'
        'PowerAutomate'
        'ZuneMusic'
        'WindowsSoundRecorder'
        'WindowsAlarms'
        'WidgetsPlatformRuntime'
        'WebExperience'
        'ParentalControls'
        'Narrator'
        'SecureAssessmentBrowser'
        'AssignedAccessLockApp'
        'PrintQueueActionCenter'
        'XGpuEjectDialog'
    )
}