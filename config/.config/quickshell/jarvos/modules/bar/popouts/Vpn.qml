pragma ComponentBehavior: Bound

import qs.components
import qs.components.controls
import qs.services
import qs.config
import Quickshell
import QtQuick
import QtQuick.Layouts

// The VPN menu. Pure view: the connection itself lives in the VpnTunnels
// singleton, because this popout is unloaded whenever the menu closes and
// anything it owned — an openconnect process included — would die with it.
Item {
    id: root

    required property Item wrapper

    readonly property int contentWidth: 340
    property string copiedIp: ""

    readonly property var connectingNames: VpnTunnels.connectingNames ?? []
    readonly property var failedSessions: VpnTunnels.errorSessionViews ?? []
    readonly property var available: VpnTunnels.profiles.filter(p => !VpnTunnels.connectedProfiles.includes(p.name) && !VpnTunnels.sessionIsBusyOrErrored(p.name))
    property bool addingProfile: false
    property string addName: ""
    property string addVendor: ""
    property string addServer: ""
    property string addUser: ""

    readonly property bool canAddProfile: addName.trim().length > 0 && addVendor.trim().length > 0 && addServer.trim().length > 0

    implicitWidth: contentWidth
    implicitHeight: child.implicitHeight

    function vendorIcon(vendor: string): string {
        switch (vendor) {
        case "globalprotect":
            return "shield";
        case "fortinet":
            return "security";
        case "checkpoint":
            return "verified_user";
        default:
            return "vpn_lock";
        }
    }

    function vendorName(vendor: string): string {
        switch (vendor) {
        case "globalprotect":
            return "GlobalProtect";
        case "fortinet":
            return "Fortinet";
        case "anyconnect":
            return "AnyConnect";
        case "checkpoint":
            return "Check Point";
        default:
            return vendor ?? "";
        }
    }

    // Ticks while a login is in flight, for the elapsed counter.
    property real now: Date.now()

    function stageText(session: var): string {
        if (!session)
            return "";
        switch (session.stage) {
        case "portal":
            return `Contacting ${session.server}…`;
        case "prompt":
            return "Enter your authenticator code";
        case "browser":
            return "Finish signing in with your browser";
        case "verifying":
            return "Code sent · checking it…";
        case "tunnel":
            return session.answered ? "Code accepted · bringing the tunnel up…" : "Bringing the tunnel up…";
        default:
            return "";
        }
    }

    // Which of the three steps (server, sign-in, tunnel) the login is on.
    function stepOf(stage: string): int {
        switch (stage) {
        case "portal":
            return 0;
        case "prompt":
        case "browser":
        case "verifying":
            return 1;
        case "tunnel":
            return 2;
        default:
            return 0;
        }
    }

    function isWaiting(stage: string): bool {
        return stage === "portal" || stage === "verifying" || stage === "tunnel";
    }

    Component.onCompleted: VpnTunnels.refresh()

    Connections {
        target: root.wrapper
        function onCurrentNameChanged(): void {
            if (root.wrapper.currentName === "vpn")
                VpnTunnels.refresh();
        }
    }

    Connections {
        target: VpnTunnels
        function onAddCompleted(ok: bool): void {
            if (ok) {
                root.addingProfile = false;
                root.addName = "";
                root.addVendor = "";
                root.addServer = "";
                root.addUser = "";
            }
        }
    }

    function openAddProfile(): void {
        root.addingProfile = true;
        root.addName = "";
        root.addVendor = "";
        root.addServer = "";
        root.addUser = "";
        VpnTunnels.addError = "";
        addNameField.forceActiveFocus();
    }

    function cancelAddProfile(): void {
        root.addingProfile = false;
        root.addName = "";
        root.addVendor = "";
        root.addServer = "";
        root.addUser = "";
        VpnTunnels.addError = "";
    }

    function submitAddProfile(): void {
        if (!root.canAddProfile || VpnTunnels.addBusy)
            return;
        VpnTunnels.addProfile(root.addName, root.addVendor, root.addServer, root.addUser);
    }

    Timer {
        interval: 1000
        repeat: true
        running: root.connectingNames.length > 0
        triggeredOnStart: true
        onTriggered: root.now = Date.now()
    }

    Timer {
        id: copiedTimer

        interval: 1500
        onTriggered: root.copiedIp = ""
    }

    ColumnLayout {
        id: child

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Appearance.spacing.small

        // Header
        RowLayout {
            Layout.fillWidth: true
            spacing: Appearance.spacing.normal

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                text: VpnTunnels.connected ? "vpn_key" : "vpn_key_off"
                color: VpnTunnels.connected ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                font.pointSize: Appearance.font.size.large
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    text: "VPN"
                    font.pointSize: Appearance.font.size.normal
                    font.bold: true
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        const n = VpnTunnels.tunnels.length;
                        const c = root.connectingNames.length;
                        if (n === 0)
                            return c > 0 ? "Connecting…" : "Not connected";
                        const up = n === 1 ? "1 tunnel up" : `${n} tunnels up`;
                        return c > 0 ? `${up} · connecting…` : up;
                    }
                    color: VpnTunnels.connected || root.connectingNames.length > 0 ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3error
                    font.pointSize: Appearance.font.size.smaller
                }
            }
        }

        // Logins and authentication prompts for active sessions. The model is
        // the list of names, and each card binds to its live session, so the
        // card lives for the whole login and its transitions can animate.
        Repeater {
            model: root.connectingNames

            Card {
                id: loginCard

                required property string modelData
                readonly property var session: VpnTunnels.sessions[modelData] ?? null
                readonly property string stage: session?.stage ?? ""
                readonly property int step: root.stepOf(stage)
                readonly property int elapsed: Math.max(0, Math.floor((root.now - (session?.stageSince ?? root.now)) / 1000))
                readonly property bool waiting: root.isWaiting(stage)
                readonly property bool slow: waiting && elapsed >= 15

                tint: Colours.palette.m3surfaceContainerHigh

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.small

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.normal

                        Item {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: Appearance.font.size.normal * 1.6
                            implicitHeight: implicitWidth

                            CircularIndicator {
                                anchors.fill: parent
                                implicitSize: parent.implicitWidth
                                strokeWidth: 2
                                running: loginCard.waiting
                            }

                            MaterialIcon {
                                anchors.centerIn: parent
                                visible: !loginCard.waiting
                                text: loginCard.stage === "browser" ? "open_in_browser" : "password"
                                color: loginCard.session?.notice ? Colours.palette.m3error : Colours.palette.m3primary
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0

                            StyledText {
                                text: loginCard.modelData
                                font.bold: true
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: root.stageText(loginCard.session)
                                color: loginCard.stage === "tunnel" && loginCard.session?.answered ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                                font.pointSize: Appearance.font.size.smaller
                                elide: Text.ElideRight
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            visible: loginCard.waiting && loginCard.elapsed >= 2
                            text: `${loginCard.elapsed}s`
                            color: Colours.palette.m3onSurfaceVariant
                            font.family: Appearance.font.family.mono
                            font.pointSize: Appearance.font.size.smaller
                        }

                        IconButton {
                            icon: "close"
                            type: IconButton.Text
                            onClicked: VpnTunnels.cancel(loginCard.modelData)
                        }
                    }

                    // Three steps: server, sign-in, tunnel. Done steps are
                    // solid, the current one breathes, the rest are dim.
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Appearance.spacing.small / 2

                        Repeater {
                            model: ["Server", "Sign-in", "Tunnel"]

                            ColumnLayout {
                                id: stepItem

                                required property string modelData
                                required property int index
                                readonly property bool done: index < loginCard.step
                                readonly property bool current: index === loginCard.step

                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: 2

                                StyledRect {
                                    Layout.fillWidth: true
                                    implicitHeight: 4
                                    radius: Appearance.rounding.full
                                    color: stepItem.done || stepItem.current ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHighest

                                    SequentialAnimation on opacity {
                                        running: stepItem.current && loginCard.waiting
                                        loops: Animation.Infinite
                                        alwaysRunToEnd: true

                                        NumberAnimation {
                                            to: 0.35
                                            duration: 650
                                            easing.type: Easing.InOutSine
                                        }
                                        NumberAnimation {
                                            to: 1
                                            duration: 650
                                            easing.type: Easing.InOutSine
                                        }
                                    }
                                }

                                StyledText {
                                    text: stepItem.modelData
                                    color: stepItem.current ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                                    font.pointSize: Appearance.font.size.small
                                    font.bold: stepItem.current
                                    opacity: stepItem.done || stepItem.current ? 1 : 0.6
                                }
                            }
                        }
                    }

                    // A rejected code, or a server that is taking its time.
                    StyledText {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: {
                            if (loginCard.stage === "prompt" && loginCard.session?.notice)
                                return loginCard.session.notice;
                            if (loginCard.slow)
                                return loginCard.stage === "verifying" ? "The server is slow to check the code. Still waiting — cancel to start over." : "Still waiting on the server…";
                            return "";
                        }
                        color: loginCard.stage === "prompt" ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                        font.pointSize: Appearance.font.size.smaller
                        wrapMode: Text.WordWrap
                    }

                    // The second factor. Masked, and it never touches a command
                    // line: the value goes straight to the client's stdin.
                    RowLayout {
                        id: codeRow

                        Layout.fillWidth: true
                        visible: loginCard.stage === "prompt"
                        spacing: Appearance.spacing.small

                        transform: Translate {
                            id: shake
                        }

                        SequentialAnimation {
                            id: shakeAnim

                            NumberAnimation { target: shake; property: "x"; to: -8; duration: 50 }
                            NumberAnimation { target: shake; property: "x"; to: 8; duration: 70 }
                            NumberAnimation { target: shake; property: "x"; to: -5; duration: 60 }
                            NumberAnimation { target: shake; property: "x"; to: 3; duration: 50 }
                            NumberAnimation { target: shake; property: "x"; to: 0; duration: 40 }
                        }

                        Connections {
                            target: loginCard.session
                            function onNoticeChanged(): void {
                                if (loginCard.session?.notice)
                                    shakeAnim.restart();
                            }
                        }

                        StyledTextField {
                            id: codeField

                            Layout.fillWidth: true
                            echoMode: TextInput.Password
                            inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                            placeholderText: `${loginCard.session?.promptLabel ?? ""}…`
                            font.family: Appearance.font.family.mono

                            onVisibleChanged: if (visible)
                                forceActiveFocus()

                            onAccepted: {
                                if (text.length === 0)
                                    return;
                                const code = text;
                                text = "";
                                VpnTunnels.answer(loginCard.modelData, code);
                            }
                        }

                        IconButton {
                            icon: "send"
                            disabled: codeField.text.length === 0
                            onClicked: codeField.accepted()
                        }
                    }
                }
            }
        }

        // Connection failures, one card per profile in error
        Repeater {
            model: root.failedSessions

            Card {
                required property var modelData
                readonly property var session: modelData

                tint: Colours.palette.m3errorContainer

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.normal

                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: "error"
                        color: Colours.palette.m3onErrorContainer
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            text: `${session.profile} did not connect`
                            color: Colours.palette.m3onErrorContainer
                            font.bold: true
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: session.errorText
                            color: Colours.palette.m3onErrorContainer
                            font.pointSize: Appearance.font.size.smaller
                            wrapMode: Text.WordWrap
                        }
                    }

                    IconButton {
                        icon: "refresh"
                        type: IconButton.Text
                        activeColour: Colours.palette.m3onErrorContainer
                        onClicked: {
                            const name = session.profile;
                            VpnTunnels.dismissError(name);
                            VpnTunnels.startConnect(name);
                        }
                    }

                    IconButton {
                        icon: "close"
                        type: IconButton.Text
                        activeColour: Colours.palette.m3onErrorContainer
                        onClicked: VpnTunnels.dismissError(session.profile)
                    }
                }
            }
        }

        // One card per live tunnel. Disconnect names the profile, because
        // with two cases up at once "disconnect" alone would have to guess.
        Repeater {
            model: VpnTunnels.tunnels

            Card {
                id: tunnelCard

                required property var modelData
                readonly property string name: modelData.profile ?? modelData.iface
                readonly property var profile: VpnTunnels.profileFor(modelData.profile ?? "")
                readonly property bool fresh: VpnTunnels.justConnectedNames.includes(modelData.profile ?? "")

                tint: Colours.palette.m3primaryContainer
                border.width: fresh ? 2 : 0
                border.color: Colours.palette.m3primary

                // Arrives with a small pop so success is unmistakable.
                scale: 1
                Component.onCompleted: if (fresh)
                    popAnim.start()

                SequentialAnimation {
                    id: popAnim

                    NumberAnimation {
                        target: tunnelCard
                        property: "scale"
                        from: 0.94
                        to: 1.02
                        duration: 160
                        easing.type: Easing.OutCubic
                    }
                    NumberAnimation {
                        target: tunnelCard
                        property: "scale"
                        to: 1
                        duration: 140
                        easing.type: Easing.InOutSine
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: Appearance.padding.normal
                    spacing: Appearance.spacing.normal

                    MaterialIcon {
                        Layout.alignment: Qt.AlignVCenter
                        text: tunnelCard.fresh ? "check_circle" : root.vendorIcon(tunnelCard.profile?.vendor ?? "")
                        color: tunnelCard.fresh ? Colours.palette.m3primary : Colours.palette.m3onPrimaryContainer
                        fill: tunnelCard.fresh ? 1 : 0
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            text: tunnelCard.fresh ? `${tunnelCard.name} · connected` : tunnelCard.name
                            color: Colours.palette.m3onPrimaryContainer
                            font.bold: true
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: tunnelCard.modelData.ip
                            color: Colours.palette.m3onPrimaryContainer
                            font.family: Appearance.font.family.mono
                            font.pointSize: Appearance.font.size.smaller
                            elide: Text.ElideRight
                        }
                    }

                    IconButton {
                        icon: root.copiedIp === tunnelCard.modelData.ip ? "check" : "content_copy"
                        type: IconButton.Text
                        activeColour: Colours.palette.m3onPrimaryContainer
                        onClicked: {
                            Quickshell.execDetached(["wl-copy", tunnelCard.modelData.ip]);
                            root.copiedIp = tunnelCard.modelData.ip;
                            copiedTimer.restart();
                        }
                    }

                    IconButton {
                        icon: "link_off"
                        type: IconButton.Text
                        activeColour: Colours.palette.m3error
                        onClicked: VpnTunnels.disconnect(tunnelCard.modelData.profile ?? "")
                    }
                }
            }
        }

        IconTextButton {
            Layout.fillWidth: true
            visible: true
            icon: root.addingProfile ? "close" : "add"
            text: root.addingProfile ? "Hide add profile" : "Add profile"
            type: IconTextButton.Text
            activeColour: Colours.palette.m3primary
            onClicked: root.addingProfile ? root.cancelAddProfile() : root.openAddProfile()
        }

        Card {
            Layout.fillWidth: true
            visible: root.addingProfile
            tint: Colours.palette.m3surfaceContainerHigh

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Appearance.padding.normal
                spacing: Appearance.spacing.small

                StyledText {
                    text: "Add VPN profile"
                    font.bold: true
                    font.pointSize: Appearance.font.size.smaller
                }

                StyledTextField {
                    id: addNameField

                    Layout.fillWidth: true
                    text: root.addName
                    placeholderText: "Profile name (e.g. mte)"
                    onTextChanged: root.addName = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    text: root.addVendor
                    placeholderText: "Vendor (e.g. panorama)"
                    onTextChanged: root.addVendor = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    text: root.addServer
                    placeholderText: "Server hostname"
                    onTextChanged: root.addServer = text
                }

                StyledTextField {
                    Layout.fillWidth: true
                    text: root.addUser
                    placeholderText: "Username (optional)"
                    onTextChanged: root.addUser = text
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Appearance.spacing.small

                    CircularIndicator {
                        Layout.alignment: Qt.AlignVCenter
                        visible: VpnTunnels.addBusy
                        running: visible
                    }

                    IconButton {
                        icon: "check"
                        type: IconButton.Text
                        disabled: !root.canAddProfile || VpnTunnels.addBusy
                        onClicked: root.submitAddProfile()
                    }

                    IconButton {
                        icon: "close"
                        type: IconButton.Text
                        onClicked: root.cancelAddProfile()
                    }
                }

                StyledText {
                    visible: VpnTunnels.addError.length > 0
                    Layout.fillWidth: true
                    text: VpnTunnels.addError
                    color: Colours.palette.m3error
                    font.pointSize: Appearance.font.size.smaller
                    wrapMode: Text.WordWrap
                }
            }
        }

        // Profiles that can still be connected
        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Appearance.spacing.small
            visible: root.available.length > 0
            text: VpnTunnels.connected ? "Also connect" : "Connect"
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Appearance.font.size.smaller
        }

        Repeater {
            model: root.available

            MenuRow {
                required property var modelData

                icon: root.vendorIcon(modelData.vendor ?? "")
                label: modelData.name ?? ""
                trailing: root.vendorName(modelData.vendor ?? "")
                onTriggered: VpnTunnels.startConnect(modelData.name)
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: VpnTunnels.profiles.length === 0
            text: "No profiles yet. Add one with jarvos-vpn add."
            color: Colours.palette.m3onSurfaceVariant
            font.pointSize: Appearance.font.size.smaller
            wrapMode: Text.WordWrap
        }
    }

    component Card: StyledRect {
        property color tint

        Layout.fillWidth: true
        implicitHeight: children.length > 0 ? children[0].implicitHeight + Appearance.padding.normal * 2 : 0
        radius: Appearance.rounding.normal
        color: tint
    }

    component MenuRow: Rectangle {
        id: menuRow

        property string icon
        property string label
        property string trailing: ""
        property color accent: Colours.palette.m3onSurface
        signal triggered

        Layout.fillWidth: true
        implicitHeight: menuRowLayout.implicitHeight + Appearance.padding.small * 2
        radius: Appearance.rounding.small
        color: "transparent"

        StateLayer {
            color: menuRow.accent
            radius: menuRow.radius

            function onClicked(): void {
                menuRow.triggered();
            }
        }

        RowLayout {
            id: menuRowLayout

            anchors.fill: parent
            anchors.leftMargin: Appearance.padding.small
            anchors.rightMargin: Appearance.padding.small
            spacing: Appearance.spacing.normal

            MaterialIcon {
                Layout.alignment: Qt.AlignVCenter
                text: menuRow.icon
                color: menuRow.accent
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                Layout.fillWidth: true
                text: menuRow.label
                color: menuRow.accent
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                visible: menuRow.trailing.length > 0
                text: menuRow.trailing
                font.pointSize: Appearance.font.size.smaller
                color: Colours.palette.m3onSurfaceVariant
            }
        }
    }
}
