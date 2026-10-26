#!/usr/bin/env python3
"""Writes a synthetic pose recording so the TV app can be tested without a phone.

The motion (arm raises, squat, torso twist with reach, then steps sideways, forward and a
jump) is generated, not captured. Both hands open and close into fists throughout, and the
right hand points during the twist. Image landmarks come from a pinhole camera in portrait.
Output format: docs/pose-protocol.md.
"""
import math
import struct
import sys

FPS = 30
SECONDS = 18
MAGIC = b"MPOS"
VERSION = 1
FLAG_IMAGE_LANDMARKS = 1
FLAG_HANDS = 2
# Portrait phone camera at hip height, the player 2.5 m away.
ASPECT = 9 / 16
CAMERA_FOV = 65.0
CAMERA_HEIGHT = 0.9
DISTANCE = 2.5


def v(x, y, z):
    return (x, y, z)


def add(a, b):
    return tuple(p + q for p, q in zip(a, b))


def scale(a, s):
    return tuple(p * s for p in a)


def rot_y(p, angle):
    c, s = math.cos(angle), math.sin(angle)
    return (p[0] * c + p[2] * s, p[1], -p[0] * s + p[2] * c)


def smooth_pulse(t, start, end):
    """0 outside [start, end], rises and falls smoothly inside."""
    if t <= start or t >= end:
        return 0.0
    return math.sin(math.pi * (t - start) / (end - start)) ** 2


def pose_at(t):
    # Y-up frame, the person faces +z (towards the camera), their left side is +x.
    raise_arms = smooth_pulse(t, 0.0, 2.0) + smooth_pulse(t, 2.0, 4.0)
    squat = smooth_pulse(t, 4.5, 6.5) + smooth_pulse(t, 6.5, 8.0)
    twist = math.sin(2 * math.pi * (t - 8.0) / 4.0) * 0.6 if 8.0 < t < 12.0 else 0.0
    reach = smooth_pulse(t, 8.0, 12.0)
    head_yaw = math.sin(2 * math.pi * t / 6.0) * 0.4

    hip_l, hip_r = v(0.1, 0, 0), v(-0.1, 0, 0)

    def chest(p):
        return rot_y(p, twist)

    shoulder_l = chest(v(0.18, 0.5, 0))
    shoulder_r = chest(v(-0.18, 0.5, 0))

    lm = [v(0, 0, 0)] * 33
    lm[11], lm[12] = shoulder_l, shoulder_r
    lm[23], lm[24] = hip_l, hip_r

    # Arms: abduction from hanging (0) to above the head (~160 deg), slight elbow bend.
    for side, shoulder, (e, w, p, i, th) in ((1, shoulder_l, (13, 15, 17, 19, 21)),
                                            (-1, shoulder_r, (14, 16, 18, 20, 22))):
        a = math.radians(10 + 150 * raise_arms)
        upper = chest(v(side * math.sin(a), -math.cos(a), 0))
        if side == -1 and reach > 0:
            forward = chest(v(0, 0, 1))
            upper = tuple(u * (1 - reach) + f * reach for u, f in zip(upper, forward))
            n = math.sqrt(sum(c * c for c in upper))
            upper = scale(upper, 1 / n)
        elbow = add(shoulder, scale(upper, 0.28))
        fore = add(upper, chest(v(0, 0.2, 0.3)))
        n = math.sqrt(sum(c * c for c in fore))
        wrist = add(elbow, scale(fore, 0.25 / n))
        hand = add(wrist, scale(fore, 0.08 / n))
        lm[e], lm[w] = elbow, wrist
        lm[p] = add(hand, chest(v(side * -0.02, 0, -0.01)))
        lm[i] = add(hand, chest(v(side * 0.02, 0, 0.01)))
        lm[th] = add(hand, chest(v(side * 0.03, 0, 0.03)))

    # Legs: thighs swing forward, shins back so the feet stay under the body.
    bend = math.radians(80 * squat)
    for hip, (k, a, h, f) in ((hip_l, (25, 27, 29, 31)), (hip_r, (26, 28, 30, 32))):
        knee = add(hip, v(0, -0.42 * math.cos(bend), 0.42 * math.sin(bend)))
        ankle = add(knee, v(0, -0.42 * math.cos(bend), -0.42 * math.sin(bend)))
        lm[k], lm[a] = knee, ankle
        lm[h] = add(ankle, v(0, -0.05, -0.05))
        lm[f] = add(ankle, v(0, -0.07, 0.15))

    # Head: nose in front, ears to the sides, turning left and right.
    head = chest(v(0, 0.72, 0))
    lm[0] = add(head, rot_y(v(0, -0.02, 0.1), head_yaw))
    lm[7] = add(head, rot_y(v(0.075, 0, 0), head_yaw))
    lm[8] = add(head, rot_y(v(-0.075, 0, 0), head_yaw))
    for idx, x in ((1, 0.03), (2, 0.035), (3, 0.04), (4, -0.03), (5, -0.035), (6, -0.04)):
        lm[idx] = add(head, rot_y(v(x, 0.02, 0.085), head_yaw))
    lm[9] = add(head, rot_y(v(0.02, -0.05, 0.09), head_yaw))
    lm[10] = add(head, rot_y(v(-0.02, -0.05, 0.09), head_yaw))

    return lm


def placement_at(t):
    """Sideways to the player's left, lift off the floor, forward towards the camera."""
    side = 0.5 * smooth_pulse(t, 12.0, 13.5) - 0.5 * smooth_pulse(t, 13.5, 15.0)
    forward = 0.6 * smooth_pulse(t, 15.0, 16.5)
    lift = 0.25 * math.sin(math.pi * (t - 16.5) / 0.8) if 16.5 < t < 17.3 else 0.0
    return side, lift, forward


def rot_x(p, angle):
    c, s = math.cos(angle), math.sin(angle)
    return (p[0], p[1] * c - p[2] * s, p[1] * s + p[2] * c)


# Knuckle (or thumb base) positions of a left hand, palm towards the camera, fingers up.
FINGER_BASES = [v(-0.03, 0.02, 0.01), v(-0.025, 0.09, 0), v(-0.008, 0.095, 0),
                v(0.008, 0.09, 0), v(0.022, 0.08, 0)]
FINGER_LENGTHS = [[0.035, 0.03, 0.025]] + [[0.04, 0.025, 0.02]] * 4


def hand_at(t, left):
    """21 hand landmarks (MediaPipe order, Y up) for an opening and closing hand."""
    grip = 0.5 - 0.5 * math.cos(2 * math.pi * t / 3.0)
    pointing = not left and 8.5 < t < 11.5
    points = [v(0, 0, 0)]
    for f in range(5):
        curl = grip * (0.5 if f == 0 else 1.0)
        if pointing and f == 1:
            curl = 0.0
        angles = [0.0, 0.7 * curl, 0.5 * curl] if f == 0 else [1.4 * curl, 1.6 * curl, 0.8 * curl]
        point = FINGER_BASES[f]
        points.append(point)
        # Fingers curl towards the palm (+z) around the x axis; the thumb is tilted inwards.
        direction = v(0, 1, 0)
        total = 0.0
        for k in range(3):
            total += angles[k]
            step = rot_x(direction, total)
            if f == 0:
                step = (-step[1] * 0.7, step[1] * 0.7, step[2])
            point = add(point, scale(step, FINGER_LENGTHS[f][k]))
            points.append(point)
    if not left:
        points = [(-x, y, z) for x, y, z in points]
    return points


def project(lm, t):
    """Image landmarks, normalized to the frame, for the body standing on the floor."""
    side, lift, forward = placement_at(t)
    hip_height = -min(p[1] for p in lm[27:33])
    f = 1 / (2 * math.tan(math.radians(CAMERA_FOV) / 2))
    out = []
    for x, y, z in lm:
        depth = DISTANCE - forward - z
        u = ASPECT / 2 + f * (side + x) / depth
        v = 0.5 - f * (hip_height + lift + y - CAMERA_HEIGHT) / depth
        out.append((u / ASPECT, v))
    return out


def packet(seq, t_ms, lm, image, hands):
    flags = FLAG_IMAGE_LANDMARKS | FLAG_HANDS
    out = MAGIC + struct.pack("<BBHII", VERSION, flags, len(lm), seq, t_ms)
    # MediaPipe world landmarks: y points down, smaller z is closer to the camera.
    for x, y, z in lm:
        out += struct.pack("<ffff", x, -y, -z, 0.99)
    out += struct.pack("<f", ASPECT)
    for x, y in image:
        out += struct.pack("<ff", x, y)
    for hand in hands:
        out += struct.pack("<f", 1.0)
        for x, y, z in hand:
            out += struct.pack("<fff", x, -y, -z)
    return out


def main(path):
    with open(path, "wb") as f:
        for n in range(FPS * SECONDS):
            t = n / FPS
            lm = pose_at(t)
            hands = [hand_at(t, True), hand_at(t, False)]
            f.write(packet(n, round(t * 1000), lm, project(lm, t), hands))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "recordings/sample.mpose")
