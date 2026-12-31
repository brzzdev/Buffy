# Buffy

A background Mac app that turns trackpad and mouse Inputs into Middle Clicks and other Actions, built to replace Middle and SteerMouse.

## Language

**Input**:
Something done on a device, such as pressing button 6 or turning the wheel.
_Avoid_: Event, gesture, trigger

**Action**:
What Buffy does in response to an **Input**, such as sending a **Middle Click**.
_Avoid_: Command, response

**Binding**:
An **Input**, with or without a held modifier key, paired with an **Action**.
_Avoid_: Mapping, shortcut, rule

**Default Bindings**:
The **Bindings** Buffy starts with, before anyone changes one.
_Avoid_: Starting Bindings, presets

**Three-Finger Click**:
The **Input** of physically pressing a trackpad to left-click with three or more fingers down, not counting any that macOS marks as resting. A tap is not a click.
_Avoid_: Three-finger press

**Middle Click**:
The click other apps receive as a mouse's middle button.
_Avoid_: Wheel click, button 3
