
create_clock -name clk -period 20.000 [get_ports {clk}]

derive_clock_uncertainty

# Асинхронный ресет
set_false_path -from [get_ports {reset_n}] \
    -to [get_registers {reset_sync*}]

# Ввод от uart
set_false_path -from [get_ports {uart_rx}] \
    -to [get_registers {*|rx_meta}]

# Аснх выводы
set_false_path -to [get_ports {uart_tx}]
set_false_path -to [get_ports {led_halt}]
