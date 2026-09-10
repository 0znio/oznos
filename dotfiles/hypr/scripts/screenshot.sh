#!/bin/bash

# Capture region with Hyprshot and pipe directly to Satty overlay
hyprshot -m region -p - | satty --filename -
