#!/usr/bin/env bash
set -e

mkdir -p sim
iverilog -g2012 -o sim/sim.out rtl/testpattern.v sim/tb_testpattern.v
vvp sim/sim.out
