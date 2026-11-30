/**********************************************************************************************
                         ITESO
Module: Flush_FSM
Description:
    FSM Moore del comando 0xEE. Vacia la out_FIFO 0 completa por la UART, luego la out_FIFO 1, y asi
    hasta la N-1.
        IDLE -> CHECK -> LOAD -> SEND -> WAIT_DONE -> CHECK -> IDLE
        - CHECK:    Si la oout_FIFO actual tiene datos y la UART esta libre, va a LOAD. Si esta vacia,
                    pasa a la siguiente out_FIFO; despues de la N-1 regresa a IDLE.
        - LOAD:     Copia la cabeza de la oFIFO a Tx_Data (registro) y hace pop.
        - SEND:     Mantiene Tx_Start = 1 hasta que la UART lo acepta (Tx_Ready baja).
        - WAIT_DONE: espera a que la UART termine el frame (Tx_Ready sube).
    Parameters:
        - N: Numero de out_FIFOs.
    Input:
        - Clk.
        - Reset: Reset asincrono, activo en bajo.
        - Start_Flush: Pulso de 1 ciclo desde el Decoder (0xEE).
        - Empty_out [N]: Bandera de vacia de cada out_FIFO.
        - Head_out [N][7:0]: Cabeza de cada out_FIFO.
        - Tx_Ready: UART TX libre (Ready ya sincronizado a 111 MHz).
    Output:
        - Pop_out [N]: Pop de la out_FIFO que se esta transmitiendo.
        - Tx_Data [7:0]: Byte a transmitir.
        - Tx_Start: Peticion de transmision (nivel, activo en alto).
        - Flush_Busy: 1 mientras el flush esta en proceso.
    Owner: Victor Manuel Sandoval Maciel
    Date: 16/11/2026
**********************************************************************************************/

module Flush_FSM #(
    parameter N = 2
)(
    input logic Clk,
    input logic Reset,
    input logic Start_Flush,
    input logic Empty_out[N],
    input logic [7:0] Head_out[N],
    input logic Tx_Ready,

    output logic Pop_out[N],
    output logic [7:0] Tx_Data,
    output logic Tx_Start,
    output logic Flush_Busy
);

    localparam INDEX_WIDTH = $clog2(N);

    typedef enum logic [2:0] {
        IDLE,
        CHECK,
        LOAD,
        SEND,
        WAIT_DONE
    } state;

    state current_state, next_state;

    logic [INDEX_WIDTH-1:0] Index;      // out_FIFO que se esta vaciando

    always_comb begin
        next_state = current_state;

        case (current_state)
            IDLE: begin
                if (Start_Flush == 1'b1)
                    next_state = CHECK;
            end

            CHECK: begin
                if (Empty_out[Index] == 1'b0) begin
                    if (Tx_Ready == 1'b1)
                        next_state = LOAD;
                end
                else if (Index == N - 1) begin
                    next_state = IDLE;
                end
            end

            LOAD: begin
                next_state = SEND;
            end

            SEND: begin
                if (Tx_Ready == 1'b0)           // la UART acepto el byte
                    next_state = WAIT_DONE;
            end

            WAIT_DONE: begin
                if (Tx_Ready == 1'b1)           // la UART termino el frame
                    next_state = CHECK;
            end

            default: next_state = IDLE;
        endcase
    end

/* Registros: estado, indice y dato a transmitir */
    always_ff @(posedge Clk or negedge Reset) begin
        if (Reset == 1'b0) begin
            current_state <= IDLE;
            Index         <= '0;
            Tx_Data       <= 8'h00;
        end
        else begin
            current_state <= next_state;

            case (current_state)
                IDLE: begin
                    Index <= '0;
                end

                CHECK: begin
// out_FIFO vacia: Checa la siguiente
                    if ((Empty_out[Index] == 1'b1) && (Index != N - 1))
                        Index <= Index + 1'b1;
                end

                LOAD: begin
                    Tx_Data <= Head_out[Index];
                end

                default: begin
                end
            endcase
        end
    end

/* Salidas */
    always_comb begin
        for (int j = 0; j < N; j++)
            Pop_out[j] = 1'b0;
        Tx_Start   = 1'b0;
        Flush_Busy = 1'b1;

        case (current_state)
            IDLE: begin
                Flush_Busy = 1'b0;
            end
            LOAD: begin
                Pop_out[Index] = 1'b1;
            end
            SEND: begin
                Tx_Start = 1'b1;
            end
            default: begin
            end
        endcase
    end

endmodule

