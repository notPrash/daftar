# Daftar

Daftar means office. This is an office for your coding projects.

![the office](pics/office.jpg)

I wanted to see my projects like employees in an office and not as a list of folders. So every project on my mac gets a desk and a person. The ones I worked on lately are awake, the really old ones are sleeping on the table.

Click someone and you go to their laptop. You see what the project is about and you can give them work. That part is Claude Code running in that folder, and it asks before it changes a file or runs something.

What else is in there:

- you can walk around with WASD. If a project annoys you, hit it with the cricket bat or throw a chappal at it
- for a new project you write an appointment letter and stamp it, then it starts building
- a meeting room with 7 people. You tell them your idea and pick who talks. They really talk, and they put their stuff up on the screen. One of them is only there to say what's bad about it
- an assistant who knows all your projects
- radio, chai, a pigeon that comes in sometimes, an AC that gives up

![a meeting](pics/meeting.jpg)

(the projects in the pictures are not real ones)

## Running it

You need a Mac with an M chip, macOS 14 or newer and Apple's command line tools (`xcode-select --install`). No Xcode.

```
git clone https://github.com/notPrash/daftar.git
cd daftar
./build.sh
open ~/Applications/Daftar.app
```

To get people to actually do something you also need [Claude Code](https://claude.com/claude-code), installed and logged in. It uses your normal plan, no API key. Without it the office still opens but nobody answers you.

The first time, macOS asks if the app can look into Desktop, Documents and Downloads. It searches there and in your home folder for projects, so anything with a `.git`, `package.json` or `index.html`.

## Keys

N new project, ⌘K go to someone, C assistant, M meeting, R radio, T chai for everyone, W stand up and walk, 1-6 what you hold in your hand, Esc back, ⌘, settings

## Good to know

- Only tested on one Mac so far (M3)
- It was laggy in full screen with low power mode on. Should be better now but I haven't checked that properly yet. If it lags, try quality low in the settings
- The voices come from macOS. There is only one Indian male voice that apps can use, so four of them have the same voice with a different pitch
- The way it talks to Claude Code isn't officially documented, so an update can break it
- No tracking or anything. Your projects stay on your Mac, only what you say to Claude goes to Claude. The assistant also gets the names of your projects and what they're about
- Some lines in the code are very long, sorry

There are a few self tests, run `build/Daftar.app/Contents/MacOS/Daftar --check` after building.

This is not made by Anthropic and has nothing to do with them.

MIT license, so do what you want with it. If something breaks, open an issue.
