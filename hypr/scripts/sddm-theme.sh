#!/usr/bin/env bash
#
# A Hyprlock-identical SDDM login screen with 1:1 animations & native bullet dots.
#
#   sudo ~/.config/hypr/scripts/sddm-theme.sh [theme]
#
set -euo pipefail

REAL_USER="${SUDO_USER:-$(logname 2>/dev/null || echo "rutytoi")}"
REAL_HOME="$(getent passwd "$REAL_USER" | cut -d: -f6)"
THEME="${1:-catppuccin-mocha-flamingo}"
THEMEDIR="/usr/share/sddm/themes/$THEME"

if [ ! -d "$THEMEDIR" ]; then
    echo "theme '$THEME' not found in /usr/share/sddm/themes/." >&2
    exit 1
fi

# --- 1. point SDDM at the theme --------------------------------------------
install -d /etc/sddm.conf.d
cat > /etc/sddm.conf.d/99-theme.conf <<EOF
[Theme]
Current=$THEME
EOF
echo "SDDM theme -> $THEME"

# --- 2. backup original QML components if not already backed up ------------
if [ ! -d "$THEMEDIR/.orig-backup" ]; then
    cp -a "$THEMEDIR/Components" "$THEMEDIR/.orig-backup"
    [ -f "$THEMEDIR/theme.conf" ] && cp -a "$THEMEDIR/theme.conf" "$THEMEDIR/.orig-backup/"
    [ -f "$THEMEDIR/Main.qml" ] && cp -a "$THEMEDIR/Main.qml" "$THEMEDIR/.orig-backup/"
    echo "Original theme backed up to $THEMEDIR/.orig-backup"
fi

# --- 3. the background ------------------------------------------------------
WALL=""
for candidate in "$REAL_HOME/.config/hypr/limine/backdrop.png" \
                 "$REAL_HOME/.cache/hypr-wallpapers/current" \
                 "$REAL_HOME/Pictures/Wallpapers/wallhaven-1qo8j9_3840x2160.png"; do
    if [ -f "$candidate" ]; then
        if file "$candidate" | grep -qi "text"; then
            target_path="$(tr -d '\r\n' < "$candidate")"
            if [ -f "$target_path" ]; then
                WALL="$target_path"
                break
            fi
        elif file "$candidate" | grep -qi "image"; then
            WALL="$candidate"
            break
        fi
    fi
done

if [ -n "$WALL" ] && [ -f "$WALL" ]; then
    install -d "$THEMEDIR/backgrounds"
    install -Dm644 "$WALL" "$THEMEDIR/backgrounds/wall.png"
    echo "Limine backdrop synced to SDDM -> $THEMEDIR/backgrounds/wall.png"
fi

# --- 4. theme.conf configuration --------------------------------------------
cat > "$THEMEDIR/theme.conf" << 'EOF'
[General]
Font="JetBrainsMono Nerd Font"
FontSize=12
ClockEnabled="true"
CustomBackground="true"
LoginBackground="false"
Background="backgrounds/wall.png"
UserIcon="false"
EOF
echo "theme.conf configured (UserIcon=false, Font=JetBrainsMono Nerd Font)"

# --- 5. Main.qml: Full screen fade-in animation matching Hyprlock ----------
cat > "$THEMEDIR/Main.qml" << 'EOF'
import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import "Components"

Item {
  id: root
  height: Screen.height
  width: Screen.width

  Rectangle {
    id: background
    anchors.fill: parent
    z: 0
    color: "#1E1E2E"
  }

  Image {
    id: backgroundImage
    anchors.fill: parent
    fillMode: Image.PreserveAspectCrop
    visible: config.CustomBackground == "true" ? true : false
    z: 1
    source: config.Background
    asynchronous: false
    cache: true
    mipmap: true
    clip: true
  }

  // Hyprlock-style smooth fade-in overlay
  Rectangle {
    id: fadeOverlay
    anchors.fill: parent
    color: "#000000"
    z: 99
    opacity: 1.0

    Component.onCompleted: {
      screenFadeIn.start()
    }

    NumberAnimation {
      id: screenFadeIn
      target: fadeOverlay
      property: "opacity"
      to: 0.0
      duration: 800
      easing.type: Easing.OutCubic
    }
  }

  Item {
    id: mainPanel
    z: 3
    anchors {
      fill: parent
      margins: 50
    }
    Clock {
      id: time
      visible: config.ClockEnabled == "true" ? true : false
    }
    LoginPanel {
      id: loginPanel
      anchors.fill: parent
    }
  }
}
EOF
echo "Main.qml updated -> Full-screen Hyprlock fade-in"

# --- 6. Clock.qml: Centered 84px Bold Time + 18px Date ----------------------
cat > "$THEMEDIR/Components/Clock.qml" << 'EOF'
import QtQuick 2.15

Item {
  id: clockRoot
  anchors.horizontalCenter: parent.horizontalCenter
  anchors.bottom: parent.verticalCenter
  anchors.bottomMargin: 40
  width: 500
  height: 140

  property var dateTime: new Date()

  opacity: 0

  Component.onCompleted: {
    entranceAnim.start()
  }

  NumberAnimation {
    id: entranceAnim
    target: clockRoot
    property: "opacity"
    to: 1.0
    duration: 800
    easing.type: Easing.OutQuint
  }

  Timer {
    interval: 1000
    running: true
    repeat: true
    onTriggered: clockRoot.dateTime = new Date()
  }

  Column {
    anchors.centerIn: parent
    spacing: 8

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      text: Qt.formatDateTime(clockRoot.dateTime, "hh:mm")
      color: "#F5F5FF"
      font.pixelSize: 84
      font.family: "JetBrainsMono Nerd Font"
      font.bold: true
      renderType: Text.NativeRendering
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      text: Qt.formatDateTime(clockRoot.dateTime, "dddd, dd MMMM yyyy")
      color: "#CDD6F4"
      opacity: 0.85
      font.pixelSize: 18
      font.family: "JetBrainsMono Nerd Font"
      renderType: Text.NativeRendering
    }
  }
}
EOF
echo "Clock.qml updated -> Centered Hyprlock clock"

# --- 7. PasswordField.qml: Native Centered Bullet Dots & Glow Animation ----
cat > "$THEMEDIR/Components/PasswordField.qml" << 'EOF'
import QtQuick 2.15
import QtQuick.Controls 2.15

TextField {
  id: passwordField
  width: 280
  height: 50
  focus: true
  selectByMouse: true
  placeholderText: "Password..."
  placeholderTextColor: "#A6ADC8"
  echoMode: TextInput.Password
  passwordCharacter: "●"
  passwordMaskDelay: 0
  selectionColor: "#6C7086"
  renderType: Text.NativeRendering
  horizontalAlignment: TextInput.AlignHCenter

  font {
    family: "JetBrainsMono Nerd Font"
    pixelSize: 18
    letterSpacing: 6
    bold: false
  }

  color: checking ? "#94E2D5" : (failed ? "#F38BA8" : "#CDD6F4")

  property bool failed: false
  property bool checking: false

  background: Item {
    // Outer ambient glow ring on focus
    Rectangle {
      id: glowRect
      anchors.fill: parent
      anchors.margins: -4
      radius: 18
      color: "transparent"
      border.width: 2
      border.color: passwordField.failed ? "#F38BA8" : (passwordField.checking ? "#94E2D5" : "#8C52FF")
      opacity: (passwordField.activeFocus || passwordField.failed || passwordField.checking) ? 0.4 : 0.0

      Behavior on opacity {
        NumberAnimation { duration: 250; easing.type: Easing.OutQuint }
      }
      Behavior on border.color {
        ColorAnimation { duration: 200 }
      }
    }

    // Main pill border & fill
    Rectangle {
      id: passFieldBackground
      anchors.fill: parent
      radius: 14
      color: "#D911111B"
      border.color: passwordField.failed ? "#F38BA8" : (passwordField.checking ? "#94E2D5" : (passwordField.activeFocus ? "#7E57C2" : "#4B0082"))
      border.width: (passwordField.activeFocus || passwordField.failed || passwordField.checking) ? 3.5 : 3

      Behavior on border.color {
        ColorAnimation { duration: 200; easing.type: Easing.OutQuint }
      }
      Behavior on border.width {
        NumberAnimation { duration: 180; easing.type: Easing.OutQuint }
      }
    }
  }
}
EOF
echo "PasswordField.qml updated -> Native centered dots, glow, check/fail colors"

# --- 8. LoginPanel.qml: Animated Layout with Shake & Pulse ------------------
cat > "$THEMEDIR/Components/LoginPanel.qml" << 'EOF'
import QtQuick 2.15
import QtQuick.Window 2.15
import QtQuick.Controls 2.15
import "../assets"

Item {
  id: loginPanelRoot
  property var inputHeight: Screen.height * 0.032
  property var inputWidth: Screen.width * 0.16
  property var user: userField.text ? userField.text : (typeof userModel !== "undefined" && userModel.lastUser ? userModel.lastUser : "rutytoi")
  property var password: passwordField.text
  property var session: (sessionPanel && sessionPanel.session !== undefined) ? sessionPanel.session : (typeof sessionModel !== "undefined" ? sessionModel.lastIndex : 0)

  function doLogin() {
    if (password.length > 0) {
      passwordField.checking = true
      submitAnim.start()
    }
  }

  // Hidden UserField for binding to SDDM's userModel
  UserField {
    id: userField
    visible: false
    height: 0
    width: 0
  }

  // Bottom controls bar (power buttons & session)
  Item {
    id: bottomBar
    anchors.fill: parent
    opacity: 0

    Component.onCompleted: {
      bottomEntrance.start()
    }

    NumberAnimation {
      id: bottomEntrance
      target: bottomBar
      property: "opacity"
      to: 1.0
      duration: 800
      easing.type: Easing.OutQuint
    }

    // Bottom Center Power Controls
    Row {
      spacing: 24
      anchors {
        bottom: parent.bottom
        horizontalCenter: parent.horizontalCenter
      }
      PowerButton { id: powerButton }
      RebootButton { id: rebootButton }
      SleepButton { id: sleepButton }
      z: 5
    }

    // Bottom Right Session Selection
    Column {
      spacing: 8
      anchors {
        bottom: parent.bottom
        right: parent.right
      }
      SessionPanel { id: sessionPanel }
      z: 5
    }
  }

  // Centered Sleek Password Input Container (matching Hyprlock)
  Item {
    id: inputContainer
    width: 280
    height: 50
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.top: parent.verticalCenter
    anchors.topMargin: 15
    z: 5

    // Smooth Entrance: fade, scale, and subtle slide
    opacity: 0
    scale: 0.94

    Component.onCompleted: {
      inputEntrance.start()
    }

    ParallelAnimation {
      id: inputEntrance
      PauseAnimation { duration: 100 }
      NumberAnimation {
        target: inputContainer
        property: "opacity"
        to: 1.0
        duration: 700
        easing.type: Easing.OutQuint
      }
      NumberAnimation {
        target: inputContainer
        property: "scale"
        to: 1.0
        duration: 700
        easing.type: Easing.OutBack
      }
    }

    // Submit pulse animation
    SequentialAnimation {
      id: submitAnim
      NumberAnimation {
        target: inputContainer
        property: "scale"
        to: 0.96
        duration: 80
        easing.type: Easing.OutQuad
      }
      NumberAnimation {
        target: inputContainer
        property: "scale"
        to: 1.0
        duration: 120
        easing.type: Easing.OutBack
      }
      ScriptAction {
        script: {
          if (typeof sddm !== "undefined") {
            sddm.login(loginPanelRoot.user, loginPanelRoot.password, loginPanelRoot.session)
          }
        }
      }
    }

    // Failure shake animation (matching Hyprlock failure response)
    SequentialAnimation {
      id: failShakeAnim
      NumberAnimation { target: inputContainer; property: "anchors.horizontalCenterOffset"; to: 14; duration: 45; easing.type: Easing.InOutQuad }
      NumberAnimation { target: inputContainer; property: "anchors.horizontalCenterOffset"; to: -14; duration: 45; easing.type: Easing.InOutQuad }
      NumberAnimation { target: inputContainer; property: "anchors.horizontalCenterOffset"; to: 10; duration: 45; easing.type: Easing.InOutQuad }
      NumberAnimation { target: inputContainer; property: "anchors.horizontalCenterOffset"; to: -10; duration: 45; easing.type: Easing.InOutQuad }
      NumberAnimation { target: inputContainer; property: "anchors.horizontalCenterOffset"; to: 5; duration: 45; easing.type: Easing.InOutQuad }
      NumberAnimation { target: inputContainer; property: "anchors.horizontalCenterOffset"; to: -5; duration: 45; easing.type: Easing.InOutQuad }
      NumberAnimation { target: inputContainer; property: "anchors.horizontalCenterOffset"; to: 0; duration: 45; easing.type: Easing.InOutQuad }
      PauseAnimation { duration: 800 }
      ScriptAction {
        script: {
          passwordField.failed = false
          passwordField.text = ""
          passwordField.focus = true
        }
      }
    }

    PasswordField {
      id: passwordField
      anchors.fill: parent
      onAccepted: loginPanelRoot.doLogin()
    }
  }

  Connections {
    target: typeof sddm !== "undefined" ? sddm : null

    function onLoginFailed() {
      passwordField.checking = false
      passwordField.failed = true
      failShakeAnim.start()
    }
  }
}
EOF
echo "LoginPanel.qml updated -> Full Hyprlock style with animations"

# --- 9. Power Buttons: Hover Scaling & Smooth Glow -------------------------
for btn in PowerButton RebootButton SleepButton; do
    file="$THEMEDIR/Components/${btn}.qml"
    if [ -f "$file" ]; then
        python3 - "$file" << 'PY'
import sys, re
path = sys.argv[1]
content = open(path).read()
if "scale:" not in content:
    content = content.replace("hoverEnabled: true", "hoverEnabled: true\n    scale: hovered ? 1.15 : 1.0\n    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutQuint } }")
    open(path, "w").write(content)
PY
    fi
done
echo "PowerButton hover animations applied."

echo "=== SDDM Hyprlock Theme Successfully Applied ==="
