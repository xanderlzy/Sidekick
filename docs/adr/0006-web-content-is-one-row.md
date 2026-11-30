# WebKit audio is shown as one "Web content" row

Safari's audio is played by `com.apple.WebKit.GPU`, a system process whose parent is launchd. There's no public way to tell which app it belongs to. Rather than use private APIs (see ADR 0003) or guess, the mixer shows one "Web content" row, saved under the key `webkit.webcontent`. Changing it affects every WebKit app at once, not just Safari. Chrome isn't affected by this, because its helper processes can be traced back to Chrome.
