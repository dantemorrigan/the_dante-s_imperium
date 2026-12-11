// SPDX-License-Identifier: GPL-3.0-only
package main

import _ "embed"

//go:embed imperium-launcher-backdrop.png
var windowsLauncherBackdropPNG []byte

func init() { winLauncherBackdrop = windowsLauncherBackdropPNG }
