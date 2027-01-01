import QtQuick
import QtQuick.Controls
import QtQuick.Window

Window {
    id: root

    width: 540
    height: 560
    minimumWidth: 420
    minimumHeight: 470
    visible: true
    color: "#17171f"
    title: "Dozbit"

    property real roll: 0
    property real tilt: 0
    property real velocityX: 0
    property real velocityY: 0
    property real lastX: 0
    property real lastY: 0
    property real downX: 0
    property real downY: 0
    property real lastMoveTime: 0
    property real lastInputTime: Date.now()
    property real lastFlickTime: 0
    property real hopStarted: 0
    property real trickEnds: 0
    property real nextTrick: Date.now() + 7000
    property real caughtUntil: 0
    property real twist: 0
    property real previousTwist: 0
    property real hopOffset: 0
    property real elapsed: 0
    property real sphereRadius: Math.min(character.width * 0.29, character.height * 0.34)
    property real sphereCenterY: character.height * 0.79 - sphereRadius * 0.76 - hopOffset
    property bool pressed: false
    property bool coasting: false
    property bool mischievous: true
    property string expression: "sly"
    property string trickExpression: ""
    property string hint: "Drag to roll  ·  Flick to coast  ·  Tap to hop"

    function rollBy(dx, dy) {
        roll += dx / 128;
        tilt = Math.max(-0.2, Math.min(0.2, tilt + dy / 500));
        velocityX = dx / Math.max(0.008, (Date.now() - lastMoveTime) / 1000);
        velocityY = dy / Math.max(0.008, (Date.now() - lastMoveTime) / 1000);
        lastMoveTime = Date.now();
        lastInputTime = Date.now();
        if (Date.now() > caughtUntil)
            expression = "awake";
    }

    function startFlick() {
        var speed = Math.hypot(velocityX, velocityY);
        if (speed > 65) {
            coasting = true;
            lastFlickTime = Date.now();
        } else {
            velocityX = 0;
            velocityY = 0;
            coasting = false;
        }
    }

    function updateFrame() {
        var now = Date.now();
        var dt = 0.016;
        elapsed += dt;
        if (hopStarted > 0) {
            var hopT = (now - hopStarted) / 340;
            if (hopT >= 1) {
                hopStarted = 0;
                hopOffset = 0;
            } else {
                hopOffset = Math.sin(hopT * Math.PI) * 28;
            }
        }
        if (coasting && !pressed) {
            roll += velocityX * dt / 128;
            tilt += velocityY * dt / 1200;
            velocityX *= Math.exp(-1.9 * dt);
            velocityY *= Math.exp(-1.9 * dt);
            if (Math.hypot(velocityX, velocityY) < 12) {
                velocityX = 0;
                velocityY = 0;
                coasting = false;
                expression = "sly";
            }
        }
        if (!pressed && !coasting && now - lastInputTime > 5000) {
            expression = "sly";
            tilt *= 0.98;
            if (mischievous && now > nextTrick) {
                var tricks = ["asleep", "petted", "caught"];
                trickExpression = tricks[Math.floor(Math.random() * tricks.length)];
                trickEnds = now + 1400;
                nextTrick = now + 9000 + Math.random() * 8000;
            }
        }
        if (trickExpression !== "" && now > trickEnds)
            trickExpression = "";
        if (now > caughtUntil && expression === "caught")
            expression = "awake";
        stage.requestPaint();
        faceLayer.requestPaint();
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop {
                position: 0
                color: "#20202a"
            }
            GradientStop {
                position: 1
                color: "#14141b"
            }
        }
    }

    Column {
        anchors.fill: parent
        anchors.margins: 22
        spacing: 4

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: "DOZBIT"
            color: "#f0e5fa"
            font.pixelSize: 15
            font.weight: Font.DemiBold
            font.letterSpacing: 4
        }

        Item {
            id: character
            width: parent.width
            height: Math.max(320, parent.height - 105)

            Canvas {
                id: stage
                anchors.fill: parent

                onPaint: {
                    var ctx = getContext("2d");
                    var w = width;
                    var h = height;
                    var cx = w / 2;
                    var ground = h * 0.79;
                    var radius = Math.min(w * 0.29, h * 0.34);
                    var hop = root.hopOffset;
                    ctx.clearRect(0, 0, w, h);
                    ctx.save();
                    ctx.globalAlpha = 0.55;
                    ctx.fillStyle = "#09090d";
                    ctx.beginPath();
                    ctx.ellipse(cx, ground + 17, radius * 1.35, 18, 0, 0, Math.PI * 2);
                    ctx.fill();
                    ctx.restore();
                    var rollerY = ground - 12 - hop * 0.18;
                    for (var i = 0; i < 2; ++i) {
                        var rollerX = cx + (i === 0 ? -radius * 0.62 : radius * 0.62);
                        var tip = ctx.createRadialGradient(rollerX, rollerY, 2, rollerX, rollerY, 20);
                        tip.addColorStop(0, "#ffe3e0");
                        tip.addColorStop(0.35, root.coasting ? "#ffa989" : "#fc8ab8");
                        tip.addColorStop(1, "#9d638f");
                        ctx.save();
                        ctx.translate(rollerX, rollerY);
                        ctx.rotate((root.roll * (i === 0 ? 1 : -1)) % 0.5);
                        ctx.fillStyle = "#7b5d77";
                        ctx.beginPath();
                        ctx.ellipse(0, 13, radius * 0.37, 17, 0, 0, Math.PI * 2);
                        ctx.fill();
                        ctx.fillStyle = tip;
                        ctx.beginPath();
                        ctx.ellipse(0, 0, radius * 0.37, 17, 0, 0, Math.PI * 2);
                        ctx.fill();
                        ctx.restore();
                    }
                    ctx.fillStyle = "#40334b";
                    ctx.beginPath();
                    ctx.moveTo(cx - radius * 1.38, ground + 3);
                    ctx.quadraticCurveTo(cx, ground + 35, cx + radius * 1.38, ground + 3);
                    ctx.lineTo(cx + radius * 1.3, ground + 18);
                    ctx.quadraticCurveTo(cx, ground + 48, cx - radius * 1.3, ground + 18);
                    ctx.closePath();
                    ctx.fill();
                }
            }

            ShaderEffect {
                id: sphere
                width: root.sphereRadius * 2
                height: width
                x: (character.width - width) / 2
                y: root.sphereCenterY - height / 2
                property real roll: root.roll
                property real time: root.elapsed
                fragmentShader: Qt.resolvedUrl("shaders/ball.frag.qsb")
            }

            Canvas {
                id: faceLayer
                anchors.fill: parent

                onPaint: {
                    var ctx = getContext("2d");
                    var cx = width / 2;
                    var radius = root.sphereRadius;
                    var face = root.trickExpression || root.expression;
                    var now = Date.now();
                    var ballY = root.sphereCenterY;
                    ctx.clearRect(0, 0, width, height);
                    ctx.save();
                    ctx.translate(cx, ballY);
                    ctx.rotate(root.twist + root.tilt);
                    var blink = (Math.sin(now / 2300) > 0.994) ? 0.05 : 1;
                    var leftOpen = face === "asleep" || face === "petted" ? 0 : face === "sly" ? 0.08 : face === "caught" ? 1 : 0.72;
                    var rightOpen = face === "asleep" || face === "petted" ? 0 : face === "sly" ? 0.55 : face === "caught" ? 1 : 0.72;
                    leftOpen *= blink;
                    rightOpen *= blink;
                    var eyeY = -radius * 0.05;
                    var eyeOffset = radius * 0.37;
                    function drawEye(ex, openness, gaze) {
                        if (openness < 0.12) {
                            ctx.strokeStyle = "#35213f";
                            ctx.lineWidth = 5;
                            ctx.lineCap = "round";
                            ctx.beginPath();
                            ctx.moveTo(ex - 15, eyeY);
                            ctx.quadraticCurveTo(ex, eyeY + 9, ex + 15, eyeY - 1);
                            ctx.stroke();
                        } else {
                            ctx.fillStyle = "#fff1ea";
                            ctx.beginPath();
                            ctx.ellipse(ex, eyeY, 16, 20 * openness, 0, 0, Math.PI * 2);
                            ctx.fill();
                            ctx.fillStyle = "#35213f";
                            ctx.beginPath();
                            ctx.ellipse(ex + gaze, eyeY - 1, 6, 9 * openness, 0, 0, Math.PI * 2);
                            ctx.fill();
                            ctx.fillStyle = "#fff";
                            ctx.beginPath();
                            ctx.arc(ex + gaze - 2, eyeY - 5, 2, 0, Math.PI * 2);
                            ctx.fill();
                        }
                    }
                    drawEye(-eyeOffset, leftOpen, face === "sly" ? 5 : 0);
                    drawEye(eyeOffset, rightOpen, face === "sly" ? -5 : 0);
                    ctx.strokeStyle = "#422746";
                    ctx.lineWidth = 4;
                    ctx.lineCap = "round";
                    ctx.beginPath();
                    if (face === "petted") {
                        ctx.moveTo(-18, radius * 0.31);
                        ctx.quadraticCurveTo(0, radius * 0.42, 18, radius * 0.31);
                    } else {
                        ctx.moveTo(-16, radius * 0.31);
                        ctx.quadraticCurveTo(4, radius * (face === "caught" ? 0.48 : 0.28), 25, radius * 0.27);
                    }
                    ctx.stroke();
                    if (face === "caught") {
                        ctx.fillStyle = "rgba(255, 143, 166, 0.35)";
                        ctx.beginPath();
                        ctx.arc(-radius * 0.58, radius * 0.24, 10, 0, Math.PI * 2);
                        ctx.arc(radius * 0.58, radius * 0.24, 10, 0, Math.PI * 2);
                        ctx.fill();
                    }
                    ctx.restore();
                }
            }

            MouseArea {
                id: input
                anchors.fill: parent
                preventStealing: true
                onPressed: function (mouse) {
                    var now = Date.now();
                    var caught = false;
                    if (root.coasting && now - root.lastFlickTime > 100) {
                        root.coasting = false;
                        root.velocityX = 0;
                        root.velocityY = 0;
                        root.expression = "caught";
                        root.caughtUntil = now + 650;
                        caught = true;
                    }
                    root.pressed = true;
                    root.downX = mouse.x;
                    root.downY = mouse.y;
                    root.lastX = mouse.x;
                    root.lastY = mouse.y;
                    root.lastMoveTime = now;
                    root.lastInputTime = now;
                    root.trickExpression = "";
                    if (!caught)
                        root.expression = "awake";
                    root.hint = caught ? "Caught!  ·  Keep rolling, then let go to flick" : "Keep rolling, then let go to flick";
                }
                onPositionChanged: function (mouse) {
                    if (!pressed)
                        return;
                    root.rollBy(mouse.x - root.lastX, mouse.y - root.lastY);
                    root.lastX = mouse.x;
                    root.lastY = mouse.y;
                }
                onReleased: function (mouse) {
                    var moved = Math.hypot(mouse.x - root.downX, mouse.y - root.downY);
                    root.pressed = false;
                    if (moved < 8) {
                        root.hopStarted = Date.now();
                        if (Date.now() > root.caughtUntil)
                            root.expression = "awake";
                        root.hint = "Boing!  ·  Drag to roll him around";
                        root.velocityX = 0;
                        root.velocityY = 0;
                        root.coasting = false;
                    } else {
                        root.startFlick();
                        root.hint = root.coasting ? "Wheee!  ·  Touch him to catch" : "Drag to roll  ·  Flick to coast";
                    }
                    root.lastInputTime = Date.now();
                }
                onCanceled: {
                    root.pressed = false;
                    root.startFlick();
                }
            }

            PinchHandler {
                target: null
                onActiveChanged: {
                    if (active) {
                        root.previousTwist = rotation;
                        root.expression = "awake";
                    } else {
                        root.lastInputTime = Date.now();
                    }
                }
                onRotationChanged: {
                    root.twist += (rotation - root.previousTwist) * Math.PI / 180;
                    root.previousTwist = rotation;
                    faceLayer.requestPaint();
                }
            }
        }

        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14

            Text {
                text: root.hint
                color: "#b9a9c5"
                font.pixelSize: 13
                anchors.verticalCenter: parent.verticalCenter
            }

            Button {
                text: root.mischievous ? "Mischief: on" : "Mischief: off"
                onClicked: {
                    root.mischievous = !root.mischievous;
                    if (!root.mischievous)
                        root.trickExpression = "";
                }
            }
        }
    }

    Timer {
        interval: 16
        repeat: true
        running: true
        onTriggered: root.updateFrame()
    }
}
