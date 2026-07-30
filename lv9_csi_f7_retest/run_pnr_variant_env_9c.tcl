proc env_or_default {name default_value} {
    if {[info exists ::env($name)]} {
        return $::env($name)
    }
    return $default_value
}

set place_option [env_or_default PNR_PLACE_OPTION 0]
set route_option [env_or_default PNR_ROUTE_OPTION 1]
set route_maxfan [env_or_default PNR_ROUTE_MAXFAN 6]
set replicate_resources [env_or_default PNR_REPLICATE_RESOURCES 1]
set correct_hold [env_or_default PNR_CORRECT_HOLD 0]
set clock_route_order [env_or_default PNR_CLOCK_ROUTE_ORDER 0]

open_project fpga_csi2_lv9_f7_custom_2lane_1000m_sys_framegap.gprj
set_device -name GW1N-9C GW1N-LV9LQ144C6/I5
set_option -top_module pb_csi2_f7_custom_2lane_1000m_sys_framegap_top
set_option -output_base_name fpga_csi2_lv9_f7_custom_2lane_1000m_sys_framegap
set_option -use_jtag_as_gpio 0
set_option -use_sspi_as_gpio 1
set_option -use_mspi_as_gpio 1
set_option -timing_driven 1
set_option -clock_route_order $clock_route_order
set_option -replicate_resources $replicate_resources
set_option -place_option $place_option
set_option -route_option $route_option
set_option -route_maxfan $route_maxfan
set_option -correct_hold_violation $correct_hold
set_option -gen_text_timing_rpt 1
run all
exit
