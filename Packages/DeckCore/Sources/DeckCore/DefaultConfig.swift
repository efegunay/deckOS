import Foundation

// The layout a new config.json starts with (config.md "Format"), and the layout update for a file
// that is still the sample of earlier versions (config.md "Layouts after an update"). The default
// is docs/examples/default-config.json, written by scripts/default-layout.py and copied here byte
// for byte (DefaultConfigTests checks it; after changing the script, regenerate the example and
// paste it below). The default of versions 2 and 3, what scripts/pano-layout.py makes of the old
// sample (docs/examples/phonebox-config.json), is kept to recognise an untouched file.

extension HostConfig {
    /// A new install's config.json: Home, Claude, Mixer, Music, Deck and Apps with their own
    /// layouts, already at `currentLayoutVersion` (the remote's Home, AI, Audio and Deck tabs).
    public static var defaultConfig: HostConfig {
        // The text is fixed and checked by the tests, so it always decodes.
        try! HostConfig.decode(Data(defaultConfigJSON.utf8))
    }

    /// The default config of layout versions 2 and 3 (Home, Claude, Mac, Music, Deck, Apps, Audio).
    static var layoutV3Config: HostConfig {
        try! HostConfig.decode(Data(layoutV3ConfigJSON.utf8))
    }

    /// The sample earlier versions wrote at first launch (before the Dashboard pages). A file whose
    /// pages are exactly these was never edited, so the layout update may replace its pages.
    static var legacySamplePages: [PageConfig] {
        func key(_ id: String, _ col: Int, _ row: Int, _ title: String, _ action: Action) -> ControlConfig {
            ControlConfig(controlID: id, kind: .key, col: col, row: row, title: title, action: action)
        }
        return [
            PageConfig(pageID: "main", title: "Home", controls: [
                key("safari", 0, 0, "Safari", .openApp(bundleID: "com.apple.Safari")),
                key("finder", 1, 0, "Finder", .openApp(bundleID: "com.apple.finder")),
                key("notes", 2, 0, "Notes", .openApp(bundleID: "com.apple.Notes")),
                key("music", 3, 0, "Music", .openApp(bundleID: "com.apple.Music")),
                key("calculator", 4, 0, "Calculator", .openApp(bundleID: "com.apple.calculator")),
                key("spotlight", 0, 1, "Spotlight",
                    .keyboardShortcut(KeyboardShortcut(keyCode: 49, modifiers: [.command]))),
                key("screenshot", 1, 1, "Screenshot",
                    .keyboardShortcut(KeyboardShortcut(keyCode: 21, modifiers: [.command, .shift]))),
                key("media", 0, 2, "Media ›", .page(.go(pageID: "media"))),
                key("apps", 1, 2, "Apps ›", .page(.go(pageID: "apps"))),
                key("audio", 2, 2, "Audio ›", .page(.go(pageID: "audio"))),
                key("lock", 3, 2, "Lock Screen", .system(.lockScreen)),
                key("sleep", 4, 2, "Sleep", .system(.sleep)),
            ]),
            PageConfig(pageID: "media", title: "Media", controls: [
                key("media-back", 0, 0, "‹ Back", .page(.back)),
                key("media-prev", 1, 1, "Previous", .mediaKey(.previous)),
                key("media-play", 2, 1, "Play/Pause", .mediaKey(.playPause)),
                key("media-next", 3, 1, "Next", .mediaKey(.next)),
                key("media-down", 1, 2, "Volume −", .mediaKey(.volumeDown)),
                key("media-mute", 2, 2, "Mute", .mediaKey(.mute)),
                key("media-up", 3, 2, "Volume +", .mediaKey(.volumeUp)),
            ]),
            PageConfig(pageID: "apps", title: "Apps", controls: [], dynamic: .apps),
            PageConfig(pageID: "audio", title: "Audio", controls: [], dynamic: .audio),
        ]
    }

    /// True when the pages are the earlier sample, untouched, and every automatic page rule goes
    /// to a page the default also has.
    var isUntouchedLegacySample: Bool {
        guard pages == Self.legacySamplePages else { return false }
        let kept = Set(Self.defaultConfig.pages.map(\.pageID))
        return autoPages.allSatisfy { kept.contains($0.page) }
    }
}

/// docs/examples/default-config.json, written by scripts/default-layout.py.
let defaultConfigJSON = #"""
{
  "schemaVersion": 1,
  "pages": [
    {
      "pageID": "ana",
      "title": "Home",
      "controls": [
        {
          "controlID": "anaIhtiyac",
          "kind": "key",
          "col": 0,
          "row": 0,
          "show": "home.needsYou",
          "colSpan": 3,
          "rowSpan": 3
        },
        {
          "controlID": "anaHalkalar",
          "kind": "key",
          "col": 3,
          "row": 0,
          "show": "claude.rings",
          "colSpan": 2
        },
        {
          "controlID": "anaMuzik",
          "kind": "key",
          "col": 3,
          "row": 1,
          "show": "media.nowPlaying",
          "colSpan": 2,
          "stack": "anaYigin"
        },
        {
          "controlID": "anaHava",
          "kind": "key",
          "col": 3,
          "row": 1,
          "show": "weather",
          "colSpan": 2,
          "stack": "anaYigin"
        },
        {
          "controlID": "anaTakvim",
          "kind": "key",
          "col": 3,
          "row": 1,
          "show": "calendar.next",
          "colSpan": 2,
          "stack": "anaYigin"
        },
        {
          "controlID": "anaCPU",
          "kind": "key",
          "col": 3,
          "row": 2,
          "show": "mac.cpu",
          "colSpan": 2,
          "stack": "anaMac"
        },
        {
          "controlID": "anaBellek",
          "kind": "key",
          "col": 3,
          "row": 2,
          "show": "mac.memory",
          "colSpan": 2,
          "stack": "anaMac"
        },
        {
          "controlID": "anaGPU",
          "kind": "key",
          "col": 3,
          "row": 2,
          "show": "mac.gpu",
          "colSpan": 2,
          "stack": "anaMac"
        },
        {
          "controlID": "anaAg",
          "kind": "key",
          "col": 3,
          "row": 2,
          "show": "mac.network",
          "colSpan": 2,
          "stack": "anaMac"
        },
        {
          "controlID": "anaEnCokCPU",
          "kind": "key",
          "col": 3,
          "row": 2,
          "show": "mac.topApps",
          "colSpan": 2,
          "stack": "anaMac"
        }
      ],
      "layouts": {
        "padPortrait": {
          "anaIhtiyac": {
            "col": 0,
            "row": 0,
            "colSpan": 3,
            "rowSpan": 2
          },
          "anaHalkalar": {
            "col": 0,
            "row": 2,
            "colSpan": 3
          },
          "anaMuzik": {
            "col": 0,
            "row": 3,
            "colSpan": 3
          },
          "anaHava": {
            "col": 0,
            "row": 3,
            "colSpan": 3
          },
          "anaTakvim": {
            "col": 0,
            "row": 3,
            "colSpan": 3
          },
          "anaCPU": {
            "col": 0,
            "row": 4,
            "colSpan": 3
          },
          "anaBellek": {
            "col": 0,
            "row": 4,
            "colSpan": 3
          },
          "anaGPU": {
            "col": 0,
            "row": 4,
            "colSpan": 3
          },
          "anaAg": {
            "col": 0,
            "row": 4,
            "colSpan": 3
          },
          "anaEnCokCPU": {
            "col": 0,
            "row": 4,
            "colSpan": 3
          }
        },
        "phonePortrait": {
          "anaIhtiyac": {
            "col": 0,
            "row": 0,
            "colSpan": 4,
            "rowSpan": 2
          },
          "anaHalkalar": {
            "col": 0,
            "row": 2,
            "colSpan": 4,
            "rowSpan": 2
          },
          "anaMuzik": {
            "col": 0,
            "row": 4,
            "colSpan": 2,
            "rowSpan": 2
          },
          "anaHava": {
            "col": 0,
            "row": 4,
            "colSpan": 2,
            "rowSpan": 2
          },
          "anaTakvim": {
            "col": 0,
            "row": 4,
            "colSpan": 2,
            "rowSpan": 2
          },
          "anaCPU": {
            "col": 2,
            "row": 4,
            "colSpan": 2,
            "rowSpan": 2
          },
          "anaBellek": {
            "col": 2,
            "row": 4,
            "colSpan": 2,
            "rowSpan": 2
          },
          "anaGPU": {
            "col": 2,
            "row": 4,
            "colSpan": 2,
            "rowSpan": 2
          },
          "anaAg": {
            "col": 2,
            "row": 4,
            "colSpan": 2,
            "rowSpan": 2
          },
          "anaEnCokCPU": {
            "col": 2,
            "row": 4,
            "colSpan": 2,
            "rowSpan": 2
          }
        },
        "phoneLandscape": {
          "anaHalkalar": {
            "col": 0,
            "row": 0,
            "colSpan": 2,
            "rowSpan": 2
          },
          "anaMuzik": {
            "col": 2,
            "row": 0,
            "colSpan": 3,
            "rowSpan": 2
          },
          "anaHava": {
            "col": 2,
            "row": 0,
            "colSpan": 3,
            "rowSpan": 2
          },
          "anaTakvim": {
            "col": 2,
            "row": 0,
            "colSpan": 3,
            "rowSpan": 2
          },
          "anaIhtiyac": {
            "col": 0,
            "row": 2,
            "colSpan": 3
          },
          "anaCPU": {
            "col": 3,
            "row": 2,
            "colSpan": 2
          },
          "anaBellek": {
            "col": 3,
            "row": 2,
            "colSpan": 2
          },
          "anaGPU": {
            "col": 3,
            "row": 2,
            "colSpan": 2
          },
          "anaAg": {
            "col": 3,
            "row": 2,
            "colSpan": 2
          },
          "anaEnCokCPU": {
            "col": 3,
            "row": 2,
            "colSpan": 2
          }
        }
      }
    },
    {
      "pageID": "claude",
      "title": "Claude",
      "controls": [
        {
          "controlID": "claudeHalkalar",
          "kind": "key",
          "col": 0,
          "row": 0,
          "show": "claude.rings",
          "colSpan": 2,
          "rowSpan": 2
        },
        {
          "controlID": "claudeOturumlar",
          "kind": "key",
          "col": 2,
          "row": 0,
          "show": "claude.sessionList",
          "colSpan": 3,
          "rowSpan": 2
        },
        {
          "controlID": "claudeMacDisi",
          "kind": "key",
          "col": 0,
          "row": 2,
          "show": "claude.offMac",
          "colSpan": 4
        },
        {
          "controlID": "claudeYeni",
          "kind": "key",
          "col": 4,
          "row": 2,
          "title": "New Session",
          "action": {
            "type": "claude.newSession"
          }
        }
      ],
      "layouts": {
        "padPortrait": {
          "claudeHalkalar": {
            "col": 0,
            "row": 0,
            "colSpan": 3,
            "rowSpan": 2
          },
          "claudeOturumlar": {
            "col": 0,
            "row": 2,
            "colSpan": 3,
            "rowSpan": 2
          },
          "claudeMacDisi": {
            "col": 0,
            "row": 4,
            "colSpan": 2
          },
          "claudeYeni": {
            "col": 2,
            "row": 4
          }
        },
        "phonePortrait": {
          "claudeHalkalar": {
            "col": 0,
            "row": 0,
            "colSpan": 4,
            "rowSpan": 2
          },
          "claudeOturumlar": {
            "col": 0,
            "row": 2,
            "colSpan": 4,
            "rowSpan": 3
          },
          "claudeMacDisi": {
            "col": 0,
            "row": 5,
            "colSpan": 2
          },
          "claudeYeni": {
            "col": 2,
            "row": 5,
            "colSpan": 2
          }
        }
      }
    },
    {
      "pageID": "audio",
      "title": "Mixer",
      "dynamic": "audio"
    },
    {
      "pageID": "muzik",
      "title": "Music",
      "controls": [
        {
          "controlID": "muzikKart",
          "kind": "key",
          "col": 0,
          "row": 0,
          "show": "media.nowPlaying",
          "colSpan": 5,
          "rowSpan": 3
        }
      ],
      "layouts": {
        "padPortrait": {
          "muzikKart": {
            "col": 0,
            "row": 0,
            "colSpan": 3,
            "rowSpan": 5
          }
        },
        "phonePortrait": {
          "muzikKart": {
            "col": 0,
            "row": 0,
            "colSpan": 4,
            "rowSpan": 6
          }
        }
      }
    },
    {
      "pageID": "main",
      "title": "Deck",
      "controls": [
        {
          "controlID": "safari",
          "kind": "key",
          "col": 0,
          "row": 0,
          "title": "Safari",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.Safari"
          }
        },
        {
          "controlID": "finder",
          "kind": "key",
          "col": 1,
          "row": 0,
          "title": "Finder",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.finder"
          }
        },
        {
          "controlID": "notes",
          "kind": "key",
          "col": 2,
          "row": 0,
          "title": "Notes",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.Notes"
          }
        },
        {
          "controlID": "music",
          "kind": "key",
          "col": 3,
          "row": 0,
          "title": "Music",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.Music"
          }
        },
        {
          "controlID": "calculator",
          "kind": "key",
          "col": 4,
          "row": 0,
          "title": "Calculator",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.calculator"
          }
        },
        {
          "controlID": "spotlight",
          "kind": "key",
          "col": 0,
          "row": 1,
          "title": "Spotlight",
          "action": {
            "type": "keyboard.shortcut",
            "shortcut": {
              "keyCode": 49,
              "modifiers": [
                "command"
              ]
            }
          }
        },
        {
          "controlID": "screenshot",
          "kind": "key",
          "col": 1,
          "row": 1,
          "title": "Screenshot",
          "action": {
            "type": "keyboard.shortcut",
            "shortcut": {
              "keyCode": 21,
              "modifiers": [
                "command",
                "shift"
              ]
            }
          }
        },
        {
          "controlID": "lock",
          "kind": "key",
          "col": 2,
          "row": 1,
          "title": "Lock Screen",
          "action": {
            "type": "system",
            "action": "lockScreen"
          }
        },
        {
          "controlID": "sleep",
          "kind": "key",
          "col": 3,
          "row": 1,
          "title": "Sleep",
          "action": {
            "type": "system",
            "action": "sleep"
          }
        }
      ]
    },
    {
      "pageID": "apps",
      "title": "Apps",
      "dynamic": "apps"
    }
  ],
  "settings": {
    "allowScripts": false,
    "allowVPN": false
  },
  "layoutVersion": 4
}
"""#

/// docs/examples/phonebox-config.json: the default of layout versions 2 and 3 (before the five
/// tabs). A file whose pages are still exactly these gets today's default (update 4,
/// LayoutMigration.swift).
let layoutV3ConfigJSON = #"""
{
  "schemaVersion": 1,
  "pages": [
    {
      "pageID": "ana",
      "title": "Home",
      "controls": [
        {
          "controlID": "anaSaat",
          "kind": "key",
          "col": 0,
          "row": 0,
          "show": "clock",
          "colSpan": 3,
          "rowSpan": 2
        },
        {
          "controlID": "anaMuzik",
          "kind": "key",
          "col": 3,
          "row": 0,
          "show": "media.nowPlaying",
          "colSpan": 2,
          "rowSpan": 2,
          "stack": "anaYigin"
        },
        {
          "controlID": "anaOturumlar",
          "kind": "key",
          "col": 3,
          "row": 0,
          "show": "claude.sessionList",
          "colSpan": 2,
          "rowSpan": 2,
          "stack": "anaYigin"
        },
        {
          "controlID": "anaHava",
          "kind": "key",
          "col": 3,
          "row": 0,
          "show": "weather",
          "colSpan": 2,
          "rowSpan": 2,
          "stack": "anaYigin"
        },
        {
          "controlID": "anaTakvim",
          "kind": "key",
          "col": 3,
          "row": 0,
          "show": "calendar.next",
          "colSpan": 2,
          "rowSpan": 2,
          "stack": "anaYigin"
        },
        {
          "controlID": "safari",
          "kind": "key",
          "col": 0,
          "row": 2,
          "title": "Safari",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.Safari"
          }
        },
        {
          "controlID": "finder",
          "kind": "key",
          "col": 1,
          "row": 2,
          "title": "Finder",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.finder"
          }
        },
        {
          "controlID": "notes",
          "kind": "key",
          "col": 2,
          "row": 2,
          "title": "Notes",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.Notes"
          }
        },
        {
          "controlID": "music",
          "kind": "key",
          "col": 3,
          "row": 2,
          "title": "Music",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.Music"
          }
        },
        {
          "controlID": "calculator",
          "kind": "key",
          "col": 4,
          "row": 2,
          "title": "Calculator",
          "action": {
            "type": "app.open",
            "bundleID": "com.apple.calculator"
          }
        }
      ],
      "layouts": {
        "padPortrait": {
          "anaSaat": {
            "col": 0,
            "row": 0,
            "colSpan": 3
          },
          "anaMuzik": {
            "col": 0,
            "row": 1,
            "colSpan": 3,
            "rowSpan": 2
          },
          "anaOturumlar": {
            "col": 0,
            "row": 1,
            "colSpan": 3,
            "rowSpan": 2
          },
          "anaHava": {
            "col": 0,
            "row": 1,
            "colSpan": 3,
            "rowSpan": 2
          },
          "anaTakvim": {
            "col": 0,
            "row": 1,
            "colSpan": 3,
            "rowSpan": 2
          }
        },
        "phonePortrait": {
          "anaSaat": {
            "col": 0,
            "row": 0,
            "colSpan": 4,
            "rowSpan": 2
          },
          "anaMuzik": {
            "col": 0,
            "row": 2,
            "colSpan": 4,
            "rowSpan": 3
          },
          "anaOturumlar": {
            "col": 0,
            "row": 2,
            "colSpan": 4,
            "rowSpan": 3
          },
          "anaHava": {
            "col": 0,
            "row": 2,
            "colSpan": 4,
            "rowSpan": 3
          },
          "anaTakvim": {
            "col": 0,
            "row": 2,
            "colSpan": 4,
            "rowSpan": 3
          },
          "safari": {
            "col": 0,
            "row": 5
          },
          "finder": {
            "col": 1,
            "row": 5
          },
          "notes": {
            "col": 2,
            "row": 5
          },
          "music": {
            "col": 3,
            "row": 5
          },
          "calculator": {
            "hidden": true
          }
        }
      }
    },
    {
      "pageID": "claude",
      "title": "Claude",
      "controls": [
        {
          "controlID": "claudeHalkalar",
          "kind": "key",
          "col": 0,
          "row": 0,
          "show": "claude.rings",
          "colSpan": 2,
          "rowSpan": 2
        },
        {
          "controlID": "claudeOturumlar",
          "kind": "key",
          "col": 2,
          "row": 0,
          "show": "claude.sessionList",
          "colSpan": 3,
          "rowSpan": 2
        },
        {
          "controlID": "claudeToken",
          "kind": "key",
          "col": 0,
          "row": 2,
          "show": "claude.tokenRate",
          "colSpan": 2
        },
        {
          "controlID": "claudeMacDisi",
          "kind": "key",
          "col": 2,
          "row": 2,
          "show": "claude.offMac",
          "colSpan": 2
        },
        {
          "controlID": "claudeYeni",
          "kind": "key",
          "col": 4,
          "row": 2,
          "title": "New Session",
          "action": {
            "type": "claude.newSession"
          }
        }
      ],
      "layouts": {
        "padPortrait": {
          "claudeHalkalar": {
            "col": 0,
            "row": 0,
            "colSpan": 3,
            "rowSpan": 2
          },
          "claudeOturumlar": {
            "col": 0,
            "row": 2,
            "colSpan": 3
          },
          "claudeToken": {
            "col": 0,
            "row": 3,
            "colSpan": 2
          },
          "claudeYeni": {
            "col": 2,
            "row": 3
          },
          "claudeMacDisi": {
            "col": 0,
            "row": 4,
            "colSpan": 3
          }
        },
        "phonePortrait": {
          "claudeHalkalar": {
            "col": 0,
            "row": 0,
            "colSpan": 4,
            "rowSpan": 2
          },
          "claudeToken": {
            "col": 0,
            "row": 2,
            "colSpan": 2,
            "rowSpan": 2
          },
          "claudeMacDisi": {
            "col": 2,
            "row": 2,
            "colSpan": 2
          },
          "claudeYeni": {
            "col": 2,
            "row": 3,
            "colSpan": 2
          },
          "claudeOturumlar": {
            "col": 0,
            "row": 4,
            "colSpan": 4,
            "rowSpan": 2
          }
        }
      }
    },
    {
      "pageID": "durum",
      "title": "Mac",
      "controls": [
        {
          "controlID": "durumCPU",
          "kind": "key",
          "col": 0,
          "row": 0,
          "show": "mac.cpu",
          "colSpan": 2,
          "rowSpan": 2
        },
        {
          "controlID": "durumBellek",
          "kind": "key",
          "col": 2,
          "row": 0,
          "show": "mac.memory",
          "colSpan": 2,
          "rowSpan": 2
        },
        {
          "controlID": "durumGPU",
          "kind": "key",
          "col": 0,
          "row": 2,
          "show": "mac.gpu",
          "colSpan": 2
        },
        {
          "controlID": "durumAg",
          "kind": "key",
          "col": 2,
          "row": 2,
          "show": "mac.network",
          "colSpan": 2
        },
        {
          "controlID": "durumEnCokCPU",
          "kind": "key",
          "col": 4,
          "row": 0,
          "show": "mac.topApps",
          "rowSpan": 3
        }
      ],
      "layouts": {
        "padPortrait": {
          "durumCPU": {
            "col": 0,
            "row": 0,
            "colSpan": 2,
            "rowSpan": 2
          },
          "durumEnCokCPU": {
            "col": 2,
            "row": 0,
            "rowSpan": 2
          },
          "durumBellek": {
            "col": 0,
            "row": 2,
            "colSpan": 3
          },
          "durumGPU": {
            "col": 0,
            "row": 3,
            "colSpan": 3
          },
          "durumAg": {
            "col": 0,
            "row": 4,
            "colSpan": 3
          }
        },
        "phonePortrait": {
          "durumCPU": {
            "col": 0,
            "row": 0,
            "colSpan": 2,
            "rowSpan": 2
          },
          "durumBellek": {
            "col": 2,
            "row": 0,
            "colSpan": 2,
            "rowSpan": 2
          },
          "durumGPU": {
            "col": 0,
            "row": 2,
            "colSpan": 2,
            "rowSpan": 2
          },
          "durumAg": {
            "col": 2,
            "row": 2,
            "colSpan": 2,
            "rowSpan": 2
          },
          "durumEnCokCPU": {
            "col": 0,
            "row": 4,
            "colSpan": 4,
            "rowSpan": 2
          }
        }
      }
    },
    {
      "pageID": "muzik",
      "title": "Music",
      "controls": [
        {
          "controlID": "muzikKart",
          "kind": "key",
          "col": 0,
          "row": 0,
          "show": "media.nowPlaying",
          "colSpan": 4,
          "rowSpan": 3
        },
        {
          "controlID": "muzikSes",
          "kind": "fader",
          "col": 4,
          "row": 0,
          "rowSpan": 3,
          "title": "Volume",
          "action": {
            "type": "mixr.output.volume"
          }
        }
      ],
      "layouts": {
        "padPortrait": {
          "muzikKart": {
            "col": 0,
            "row": 0,
            "colSpan": 3,
            "rowSpan": 4
          },
          "muzikSes": {
            "col": 0,
            "row": 4,
            "colSpan": 3
          }
        },
        "phonePortrait": {
          "muzikKart": {
            "col": 0,
            "row": 0,
            "colSpan": 4,
            "rowSpan": 5
          },
          "muzikSes": {
            "col": 0,
            "row": 5,
            "colSpan": 4
          }
        }
      }
    },
    {
      "pageID": "main",
      "title": "Deck",
      "controls": [
        {
          "controlID": "spotlight",
          "kind": "key",
          "col": 0,
          "row": 0,
          "title": "Spotlight",
          "action": {
            "type": "keyboard.shortcut",
            "shortcut": {
              "keyCode": 49,
              "modifiers": [
                "command"
              ]
            }
          }
        },
        {
          "controlID": "screenshot",
          "kind": "key",
          "col": 1,
          "row": 0,
          "title": "Screenshot",
          "action": {
            "type": "keyboard.shortcut",
            "shortcut": {
              "keyCode": 21,
              "modifiers": [
                "command",
                "shift"
              ]
            }
          }
        },
        {
          "controlID": "lock",
          "kind": "key",
          "col": 2,
          "row": 0,
          "title": "Lock Screen",
          "action": {
            "type": "system",
            "action": "lockScreen"
          }
        },
        {
          "controlID": "sleep",
          "kind": "key",
          "col": 3,
          "row": 0,
          "title": "Sleep",
          "action": {
            "type": "system",
            "action": "sleep"
          }
        }
      ]
    },
    {
      "pageID": "apps",
      "title": "Apps",
      "dynamic": "apps"
    },
    {
      "pageID": "audio",
      "title": "Audio",
      "dynamic": "audio"
    }
  ],
  "settings": {
    "allowScripts": false,
    "allowVPN": false
  },
  "layoutVersion": 3
}
"""#
