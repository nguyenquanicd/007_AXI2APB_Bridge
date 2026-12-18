# 007_AXI2APB_Bridge - RTL lint, rule check and regression.
# Run with GNU make (MSYS2/Git Bash on Windows). OSS CAD Suite is used for Verilator/slang/iverilog.
PY       ?= C:/Users/PC/AppData/Local/Programs/Python/Python312/python.exe
SKILL    ?= C:/Users/PC/.dsh/skills/vlsit-rtl-generator/scripts
OSSCAD   ?= C:/Tools/oss-cad-suite

# Put OSS CAD Suite bin/ and lib/ on PATH so iverilog/vvp find their DLLs.
ifneq ($(strip $(OSSCAD)),)
  ifneq ($(wildcard $(OSSCAD)/bin),)
    OSSCAD_P := $(or $(shell cygpath -u "$(OSSCAD)" 2>/dev/null),$(OSSCAD))
    PATHSEP  := $(if $(findstring ;,$(PATH)),;,:)
    export PATH := $(OSSCAD_P)/bin$(PATHSEP)$(OSSCAD_P)/lib$(PATHSEP)$(PATH)
  endif
endif

IVERILOG ?= iverilog
VVP      ?= vvp

FLIST    := rtl/filelist.f
TOP      := m_axi2apb_bridge
# RTL sources in filelist order; filelist paths are relative to rtl/ and use // comments.
RTL_SRCS := $(addprefix rtl/,$(filter %.sv %.v,$(shell sed -e 's://.*::' $(FLIST))))
TB_TOP   := tb_axi2apb_bug001
TB_SRCS  := verification/env/tb_axi2apb_bug001.sv
SIM_DIR  := verification/sim/$(TB_TOP)
# iverilog needs a writable temporary folder; MSYS2 make can start with TMP/TEMP unset,
# and iverilog then falls back to C:\TEMP, which may not exist.
ifeq ($(strip $(TMP)),)
  export TMP  := $(CURDIR)/$(SIM_DIR)
  export TEMP := $(TMP)
endif
# Directed testcases run by 'make verify'; override with TESTS="<name> ...".
TESTS    ?= T_WR_INCR2 T_WR_WRAP4 T_WR_FIXED2 T_WR_INCR4K T_RD_INCR2

.PHONY: help lint rule verify

help:
	@echo "make lint    - Verilator lint of $(FLIST)"
	@echo "make rule    - VLSIT RTL rule check (v2)"
	@echo "make verify  - compile $(TB_TOP) with iverilog and run TESTS:"
	@echo "               $(TESTS)"
	@echo "               fails unless every test exits 0 and prints 'TEST <name> PASS'"

lint:
	$(PY) $(SKILL)/vlsit_lint_rtl.py lint $(FLIST) --top $(TOP) --tool verilator

rule:
	$(PY) $(SKILL)/vlsit_rtl_check.py check rtl

# A test passes only when vvp exits 0 AND its log has 'TEST <name> PASS'. The target fails
# when any test fails or when no test ran, so automation never sees an empty success.
verify: $(SIM_DIR)/$(TB_TOP).vvp
	@pass=0; fail=0; \
	for t in $(TESTS); do \
	  if $(VVP) -n $< +TEST=$$t > $(SIM_DIR)/$$t.log 2>&1 && \
	     grep -q "^TEST $$t PASS" $(SIM_DIR)/$$t.log; then \
	    echo "PASS $$t"; pass=$$((pass+1)); \
	  else \
	    echo "FAIL $$t (log: $(SIM_DIR)/$$t.log)"; fail=$$((fail+1)); \
	  fi; \
	done; \
	echo "verify: $$pass passed, $$fail failed"; \
	test $$fail -eq 0 && test $$pass -gt 0

$(SIM_DIR)/$(TB_TOP).vvp: $(RTL_SRCS) $(TB_SRCS) | $(SIM_DIR)
	$(IVERILOG) -g2012 -o $@ -s $(TB_TOP) $(RTL_SRCS) $(TB_SRCS)

$(SIM_DIR):
	mkdir -p $@
