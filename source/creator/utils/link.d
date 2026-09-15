/*
    Copyright © 2020-2023, Inochi2D Project
    Distributed under the 2-Clause BSD License, see LICENSE file.
    
    Authors: Luna Nielsen
*/
module creator.utils.link;
import std.process;

/**
    Opens a link with the user's preferred webbrowser
*/
void incOpenLink(string link) {
    import creator.core.automation : incAutomationBlockDesktopAction;
    if (incAutomationBlockDesktopAction()) return;
    version(Windows) {
        browse(link);
    } else version(OSX) {
        browse(link);
    } else version(Posix) {
        browse(link);
    }
}
