# CKonnekt /kəˈnɛkt/
A native macOS client for KDE Connect.

<img width="1280" height="640" alt="ckonnekt_github" src="assets/ckonnekt_github.jpg" />

Inspired by [Scott Jenson's talk](https://youtu.be/1fZTOjd_bOQ?t=2269) I made a thing, instead of waiting for someone else to do it. It's not KDE Connect 2.0, but at least a MacOS look-and-feeling KDE Connect for MacOS.

Having replaced iOS with GrapheneOS, but still running MacOS on my 2020 Intel iMac, I missed the convenience of handover between the iOS and MacOS. KDE Connect to the rescue. 

But. It had KDE chrome and little of the cohesion/fluidity I, as a Mac user, have become accustomed to.

Luckily, as a non-programming UX designer, with the help of [BAMA - Build Any Mac App](https://github.com/daveebbelaar/bama) and my little LLM helpers, I now have a Mac app that runs and feels like one, with all the bells, whistles and conveniences KDE Connect provides.

For now it's been tested on Intel macs with MacOS Tahoe (26) and plays well with GrapheneOS (and therefore probably vanilla Android as well). Apple Silicon Macs build it too: CI builds and tests a universal (Intel + Apple Silicon) app on an Apple Silicon runner, and `./build.sh --arch universal` (or `--arch arm64`) builds a native app from source.

[![Buy Me A Coffee](https://img.shields.io/badge/Buy%20Me%20a%20Coffee-ffdd00?style=for-the-badge&logo=buy-me-a-coffee&logoColor=black)](https://buymeacoffee.com/tfriberg)
