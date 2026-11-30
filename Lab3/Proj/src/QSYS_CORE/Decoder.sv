/******************************************************************************************
Description:
    FSM Moore, interpreta los bytes recibidos por la UART (dominio 111 MHz).
    Transiciones: 
        IDLE -> GET_SRC -> GET_DST -> GET_DATA (Count bytes) -> IDLE
    
    Solo en IDLE se interpretan comandos.
    Dentro de GET_DATA todo byte es dato (osea que 0x55 o 0xEE no son comandos). 
    Todos los estados avanzan unicamente cuando Rx_Valid = 1.
    Comandos en IDLE:
        - 0xE0/E1/E2/E4/E8: Cambia Src_Mask (osea in_FIFOs habilitadas). 
        - 0xF1-0xFF: Mensaje de x bytes. F0 y cualquier otro byte se ignoran.
        - 0x55: Enable_Mux = 1 (los arbitros jugar).
        - 0xEE: Pulso Start_Flush y Enable_Mux = 0.
    Parameters:
        - M: Numero de iin_FIFOs (minimo 2, por que se aguita).
        - N: Numero de out_FIFOs (minimo 2, por que se aguita).
    Input:
        - Clk: Reloj.
        - Reset: Reset asincrono, activo en bajo.
        - Rx_Data [7:0]: Byte recibido.
        - Rx_Valid: Pulso de 1 ciclo, indica que Rx_Data es un byte nuevo.
    Output:
        - Push_in [M]: Push hacia la in_FIFO elegida (1 ciclo por byte de dato).
        - Data_in [8 + $clog2(N) - 1:0]: {dst, dato}, compartido por las M in_FIFOs.
        - Enable_Mux: Habilita a los arbitros.
        - Start_Flush: Pulso de 1 ciclo hacia la Flush FSM.
    Owner: Victor Manuel Sandoval Maciel
    Date: 16/11/2026
**********************************************************************************************/
import QSYS_pkg::*;

module Decoder #(
    parameter M = 4,
    parameter N = 2
)(
    input logic Clk,
    input logic Reset,
    input logic [7:0] Rx_Data,
    input logic Rx_Valid,

    output logic Push_in [M],
    output logic [ 8 + $clog2(N) - 1:0] Data_in,
    output logic Enable_Mux,
    output logic Start_Flush
);

    localparam SRC_WIDTH = $clog2(M);
    localparam DST_WIDTH = $clog2(N);

// estados
    typedef enum logic [1:0] {
        IDLE,
        GET_SRC,
        GET_DST,
        GET_DATA
    } state;

    state current_state, next_state;

    logic [7:0] Src_Mask;       // opcion - 1 (0, 1, 3, 7 o M-1)
    logic [SRC_WIDTH-1:0] Src;  // iFIFO destino del mensaje actual
    logic [DST_WIDTH-1:0] Dst;  // oFIFO destino del mensaje actual
    logic [3:0] Count;          // bytes de dato que faltan
    logic [7:0] Src_Masked;     // Rx_Data & Src_Mask
    logic Is_Fill_Cmd;          // Rx_Data es 0xF1-0xFF

/* Limita la mascara a las in_FIFOs activas */
    function automatic logic [7:0] Clamp_Mask(input logic [7:0] Mask);
        if (Mask > M - 1)
            Clamp_Mask = M - 1;
        else
            Clamp_Mask = Mask;
    endfunction

/* Decodificacion auxiliar */
    always_comb begin
        Src_Masked = Rx_Data & Src_Mask;

        if ((Rx_Data[7:4] == CMD_FILL_HIGH) && (Rx_Data[3:0] != 4'h0))
            Is_Fill_Cmd = 1'b1;
        else
            Is_Fill_Cmd = 1'b0;
    end

    always_comb begin
        next_state = current_state;

        case (current_state)
            IDLE: begin
                if ((Rx_Valid == 1'b1) && (Is_Fill_Cmd == 1'b1))
                    next_state = GET_SRC;
            end

            GET_SRC: begin
                if (Rx_Valid == 1'b1)
                    next_state = GET_DST;
            end

            GET_DST: begin
                if (Rx_Valid == 1'b1)
                    next_state = GET_DATA;
            end

            GET_DATA: begin
                if ((Rx_Valid == 1'b1) && (Count == 4'd1))
                    next_state = IDLE;
            end

            default: next_state = IDLE;
        endcase
    end

/* Registros: estado, mascara, src, dst, contador y Enable_Mux */
    always_ff @(posedge Clk or negedge Reset) begin
        if (Reset == 1'b0) begin
            current_state <= IDLE;
            Src_Mask      <= M - 1;         // todas habilitadas
            Src           <= '0;
            Dst           <= '0;
            Count         <= 4'd0;
            Enable_Mux    <= 1'b0;
        end
        else begin
            current_state <= next_state;

            if (Rx_Valid == 1'b1) begin
                case (current_state)
                    IDLE: begin
                        case (Rx_Data)
                            CMD_ENABLE_ALL: Src_Mask   <= M - 1;
                            CMD_ENABLE_1:   Src_Mask   <= Clamp_Mask(8'd0);
                            CMD_ENABLE_2:   Src_Mask   <= Clamp_Mask(8'd1);
                            CMD_ENABLE_4:   Src_Mask   <= Clamp_Mask(8'd3);
                            CMD_ENABLE_8:   Src_Mask   <= Clamp_Mask(8'd7);
                            CMD_START_MUX:  Enable_Mux <= 1'b1;
                            CMD_FLUSH:      Enable_Mux <= 1'b0;
                            default: begin
                                if (Is_Fill_Cmd == 1'b1)
                                    Count <= Rx_Data[3:0];
                            end
                        endcase
                    end

                    GET_SRC: begin
                        Src <= Src_Masked[SRC_WIDTH-1:0];
                    end

                    GET_DST: begin
                        Dst <= Rx_Data[DST_WIDTH-1:0];      // DST % N
                    end

                    GET_DATA: begin
                        Count <= Count - 4'd1;
                    end

                    default: begin
                    end
                endcase
            end
        end
    end

/* Salidas */
    assign Data_in = {Dst, Rx_Data};

    always_comb begin
        for (int i = 0; i < M; i++)
            Push_in[i] = 1'b0;
        Start_Flush = 1'b0;

        if (Rx_Valid == 1'b1) begin
            if (current_state == GET_DATA)
                Push_in[Src] = 1'b1;

            if ((current_state == IDLE) && (Rx_Data == CMD_FLUSH))
                Start_Flush = 1'b1;
        end
    end

endmodule

