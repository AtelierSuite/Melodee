//
//  MainMenuBuilder+Controls.swift
//  Melodee
//

import AppKit

extension MainMenuBuilder {

    static func controlsMenu() -> NSMenu {
        let menu = NSMenu(title: MacText.string("Menu.Controls"))
        menu.addItem(item("NowPlaying.Play", action: #selector(AppDelegate.togglePlayPause(_:)), keyEquivalent: " ", modifiers: []))
        menu.addItem(.separator())
        menu.addItem(item(
            "NowPlaying.Next",
            action: #selector(AppDelegate.nextTrack(_:)),
            keyEquivalent: arrowKey(NSRightArrowFunctionKey)
        ))
        menu.addItem(item(
            "NowPlaying.Previous",
            action: #selector(AppDelegate.previousTrack(_:)),
            keyEquivalent: arrowKey(NSLeftArrowFunctionKey)
        ))
        menu.addItem(.separator())
        menu.addItem(item("Toolbar.PlayAll", action: #selector(MainWindowController.playAll(_:))))
        menu.addItem(item("Toolbar.Shuffle", action: #selector(MainWindowController.shuffleAll(_:))))
        menu.addItem(item(
            "Menu.ShuffleIncludingFolders",
            action: #selector(MainWindowController.shuffleIncludingFolders(_:))
        ))
        menu.addItem(.separator())
        let repeatItem = item("NowPlaying.Repeat", action: nil)
        let repeatMenu = NSMenu()
        let modes: [(String, RepeatMode)] = [("Repeat.Off", .none), ("Repeat.All", .all), ("Repeat.One", .single)]
        for (key, mode) in modes {
            let modeItem = item(key, action: #selector(AppDelegate.setRepeatMode(_:)))
            modeItem.representedObject = mode.rawValue
            repeatMenu.addItem(modeItem)
        }
        repeatItem.submenu = repeatMenu
        menu.addItem(repeatItem)
        menu.addItem(skipButtonsItem())
        menu.addItem(item("LevelVolume", action: #selector(AppDelegate.toggleLevelVolume(_:))))
        let videoEngineItem = item("VideoEngine.Title", action: nil)
        let videoEngineMenu = NSMenu()
        let engines: [(String, VideoEngine)] = [("VideoEngine.Default", .standard), ("VideoEngine.Extended", .extended)]
        for (key, engine) in engines {
            let engineItem = item(key, action: #selector(AppDelegate.setVideoEngine(_:)))
            engineItem.representedObject = engine.rawValue
            videoEngineMenu.addItem(engineItem)
        }
        videoEngineItem.submenu = videoEngineMenu
        menu.addItem(videoEngineItem)
        menu.addItem(subtitlesMenuItem())
        menu.addItem(.separator())
        menu.addItem(item("Queue.Clear", action: #selector(AppDelegate.clearQueue(_:))))
        return menu
    }

    /// Dynamically populated submenu for video subtitles & synced lyrics.
    private static func subtitlesMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: MacText.shared("Subtitles.MenuTitle"), action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: MacText.shared("Subtitles.MenuTitle"))
        submenu.delegate = NSApp.delegate as? NSMenuDelegate
        item.submenu = submenu
        return item
    }

    /// Chooses whether the previous and next buttons change tracks or skip within the file.
    private static func skipButtonsItem() -> NSMenuItem {
        let skipButtonsItem = item("SkipButtons.Title", action: nil)
        let skipButtonsMenu = NSMenu()
        let modes: [(String, SkipButtonMode)] = [
            ("SkipButtons.Automatic", .automatic),
            ("SkipButtons.Tracks", .tracks),
            ("SkipButtons.FifteenSeconds", .fifteenSeconds)
        ]
        for (key, mode) in modes {
            let modeItem = item(key, action: #selector(AppDelegate.setSkipButtonMode(_:)))
            modeItem.representedObject = mode.rawValue
            skipButtonsMenu.addItem(modeItem)
        }
        skipButtonsItem.submenu = skipButtonsMenu
        return skipButtonsItem
    }
}
