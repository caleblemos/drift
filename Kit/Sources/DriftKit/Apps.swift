import Foundation

/// Names for bundle IDs, and which apps are made for scrolling.
public enum Apps {
    private static let feeds: [String: String] = [
        "com.burbn.instagram": "Instagram", "com.burbn.barcelona": "Threads", "com.zhiliaoapp.musically": "TikTok", "com.google.ios.youtube": "YouTube",
        "com.atebits.Tweetie2": "X", "com.reddit.Reddit": "Reddit", "com.toyopagroup.picaboo": "Snapchat", "com.facebook.Facebook": "Facebook",
        "pinterest": "Pinterest", "tv.twitch": "Twitch", "xyz.blueskyweb.app": "Bluesky", "com.linkedin.LinkedIn": "LinkedIn", "com.tumblr.tumblr": "Tumblr",
        "com.netflix.Netflix": "Netflix", "com.hulu.plus": "Hulu", "com.disney.disneyplus": "Disney+", "com.cardify.tinder": "Tinder",
        "co.hinge.mobile.ios": "Hinge", "AlexisBarreyat.BeReal": "BeReal"
    ]
    private static let others: [String: String] = [
        "com.apple.mobilesafari": "Safari", "com.apple.Safari": "Safari", "com.google.chrome.ios": "Chrome", "com.google.Chrome": "Chrome",
        "company.thebrowser.Browser": "Arc", "com.apple.MobileSMS": "Messages", "com.apple.mobilephone": "Phone", "com.apple.mobilemail": "Mail", "com.apple.mail": "Mail",
        "com.google.Gmail": "Gmail", "com.google.GoogleMobile": "Google", "com.apple.InCallService": "Phone", "com.apple.findmy": "Find My",
        "com.life360.safetymap": "Life360", "com.withopal.opal": "Opal", "com.apple.camera": "Camera", "com.apple.mobileslideshow": "Photos", "com.apple.Maps": "Maps", "com.google.Maps": "Google Maps",
        "com.apple.mobilenotes": "Notes", "com.apple.mobilecal": "Calendar", "com.apple.iCal": "Calendar", "com.apple.mobiletimer": "Clock", "com.apple.Preferences": "Settings",
        "com.apple.systempreferences": "Settings", "com.apple.facetime": "FaceTime", "com.apple.podcasts": "Podcasts", "com.apple.finder": "Finder", "com.apple.dt.Xcode": "Xcode",
        "com.apple.iphonesimulator": "Simulator", "com.googlecode.iterm2": "iTerm", "com.microsoft.VSCode": "VS Code", "com.todesktop.230313mzl4w4u92": "Cursor",
        "com.facebook.Messenger": "Messenger", "net.whatsapp.WhatsApp": "WhatsApp", "ph.telegra.Telegraph": "Telegram", "com.hammerandchisel.discord": "Discord",
        "com.hnc.Discord": "Discord", "com.tinyspeck.chatlyio": "Slack", "com.tinyspeck.slackmacgap": "Slack", "com.spotify.client": "Spotify", "com.openai.chat": "ChatGPT",
        "com.anthropic.claude": "Claude", "com.anthropic.claudefordesktop": "Claude", "notion.id": "Notion", "com.duolingo.DuolingoMobile": "Duolingo", "com.amazon.Amazon": "Amazon"
    ]

    public static func isFeed(_ app: String) -> Bool { feeds[app] != nil }

    public static func name(_ app: String) -> String {
        if let known = feeds[app] ?? others[app] { return known }
        let vague: Set = ["app", "ios", "iphone", "mobile", "client", "mac", "macos", "prod", "release"]
        let parts = app.split(separator: ".").map(String.init)
        let word = parts.last { !vague.contains($0.lowercased()) } ?? app
        let spaced = word.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).replacingOccurrences(of: "[-_]", with: " ", options: .regularExpression)
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }
}
