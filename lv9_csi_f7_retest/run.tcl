open_project fpga_csi2_lv9_f7_custom_2lane_1000m_sys_framegap.gprj
set_device -name GW1N-9C GW1N-LV9LQ144C6/I5
set_option -top_module pb_csi2_f7_custom_2lane_1000m_sys_framegap_top
set_option -output_base_name fpga_csi2_lv9_f7_custom_2lane_1000m_sys_framegap
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -clock_route_order 0
set_option -replicate_resources 0
set_option -place_option 2
set_option -route_option 1
set_option -route_maxfan 5
set_option -correct_hold_violation 0
set_option -gen_text_timing_rpt 1
run all
exit
