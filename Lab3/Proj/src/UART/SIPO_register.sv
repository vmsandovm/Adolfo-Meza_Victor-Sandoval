/**********************************************************************************************
                         ITESO
Module: SIPO_register
Description:
    Registro de corrimiento serie a paralelo del Rx. Cada vez que SIPO_load vale 1 entra el
    bit de rx_sync por el MSB y los demas se recorren a la derecha. Como la UART manda primero
    el LSB, despues de DW cargas Data_out queda con el byte en orden.
    Parameters:
        - DW: Ancho del dato en bits.
    Input:
        - clk: Clk del sistema.
        - rst: Reset asincrono, activo en bajo (0 = Reset, Data_out se pone en 0).
        - SIPO_load: Carga el bit de rx_sync (lo activa la FSM en cada bit de datos).
        - rx_sync: Linea RX sincronizada.
    Output:
        - Data_out [DW-1:0]: Dato recibido en paralelo.
    Owner: Adolfo Meza
    Date: 28/09/2026
**********************************************************************************************/
module SIPO_register #(
    parameter int DW                    = 8
)(
	input logic clk, rst, SIPO_load, rx_sync,
	output logic [DW-1:0] Data_out
);

    always_ff @(posedge clk or negedge rst) begin
        if (rst == 1'b0)
            Data_out <= '0;
        else if (SIPO_load == 1'b1)
            Data_out <= {rx_sync, Data_out[DW-1:1]};
    end

endmodule

