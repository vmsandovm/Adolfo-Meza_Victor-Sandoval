/**********************************************************************************************
                         ITESO
Module: QSYS_Core
Description:
    MiniTop de QSYS. 
        - Decoder:      Interpreta los bytes de RX.
        - FIFO_in:      M FiFo (for generate) de ancho 8 + $clog2(N), guardan {dst, dato}.
        - Arbitros:     arbitros Round Robin (for generate), uno por oFIFO.
        - FIFO_out:     N FiFo (for generate) de 8 bits.
        - Flush_FSM:    Vacia las out_FIFOs por TX con el comando 0xEE.
    Interconexion (combinacional).
        - Request[j][i] = Enable_Mux && !Empty_in[i] && (dst de la cabeza de in_FIFO i == j).
        - Pop_in[i] = OR de Grant[j][i] (cada cabeza tiene un solo destino).
        - Push_out[j] = Grant_Valid[j]; Data_out[j] = dato de la in_FIFO ganadora.
    Si la out_FIFO destino esta llena, el arbitro igual da grant y la in_FIFO hace pop; la out_FIFO
    ignora el push y el dato se pierde (comportamiento del "QSYS behavior").
    Parameters:
        - M: Numero de in_FIFOs (minimo 2).
        - N: Numero de out_FIFOs y arbitros (minimo 2).
        - DEPTH: Profundidad de cada FIFO.
    Input:
        - Clk: Reloj de 111 MHz.
        - Reset: Reset, activo en alto.
        - Rx_Data [7:0]: Byte recibido (desde el "CDC" por el cambio de dominio).
        - Rx_Valid: Pulso de 1 ciclo por byte recibido (desde el CDC).
        - Tx_Ready: UART TX libre (Ready sincronizado, desde el CDC).
    Output:
        - Tx_Data [7:0]: Byte a transmitir (hacia el CDC).
        - Tx_Start: Peticion de transmision, nivel activo en alto (hacia el CDC).
        - Flush_Busy: 1 mientras se ejecuta el 0xEE.
    Owner: Victor Manuel Sandoval Maciel
    Date: 16/11/2026
**********************************************************************************************/

module QSYS_Core #(
    parameter M     = 4,
    parameter N     = 2,
    parameter DEPTH = 16
)(
    input logic Clk,
    input logic Reset,
    input logic [7:0] Rx_Data,
    input logic Rx_Valid,
    input logic Tx_Ready,

    output logic [7:0] Tx_Data,
    output logic Tx_Start,
    output logic Flush_Busy
);

    localparam DST_WIDTH  = $clog2(N);      // Destino
    localparam SRC_WIDTH  = $clog2(M);      // Fuente
    localparam IN_WIDTH  = 8 + DST_WIDTH;   // {dst, dato}

/* Decoder */
    logic Enable_Mux;
    logic Start_Flush;

/* In_FIFOs */
    logic [IN_WIDTH-1:0] Data_in;       // compartido por las M iFIFOs
    logic [IN_WIDTH-1:0] Head_in [M];
    
    logic Push_in  [M];
    logic Pop_in   [M];
    logic Full_in  [M];
    logic Empty_in [M];

/* arbitros */
    logic Request     [N][M];
    logic Grant       [N][M];
    logic Grant_Valid [N];
    logic [SRC_WIDTH-1:0] Grant_Index [N];

/* out_FIFOs */
    logic [7:0] Data_out [N];
    logic [7:0] Head_out [N];
    
    logic Push_out  [N];
    logic Pop_out   [N];
    logic Full_out  [N];
    logic Empty_out [N];

/* Decoder */
    Decoder #(.M(M), .N(N)) decoder (
        .Clk(Clk), .Reset(Reset), .Rx_Data(Rx_Data), .Rx_Valid(Rx_Valid),
        
        .Push_in(Push_in), .Data_in(Data_in), .Enable_Mux(Enable_Mux), .Start_Flush(Start_Flush)
    );

/* FIFO_in: M iFIFOs */
    genvar i;
    generate
        for (i = 0; i < M; i++) begin : gen_fifo_in
            FiFo #(.Width(IN_WIDTH), .Depth(DEPTH)) u_fifo (
                .Clk(Clk), .Reset(Reset), .Push(Push_in[i]), .Pop(Pop_in[i]),

                .DataInput(Data_in), .DataOutput(Head_in[i]), .Full(Full_in[i]), .Empty(Empty_in[i])
            );
        end
    endgenerate

// Generador de peticiones
// la in_FIFO i pide al arbitro j si el dst es j
    always_comb begin
        for (int j = 0; j < N; j++) begin
            for (int k = 0; k < M; k++) begin
                if ((Enable_Mux == 1'b1) && (Empty_in[k] == 1'b0) && (Head_in[k][IN_WIDTH-1:8] == j))
                    Request[j][k] = 1'b1;
                else
                    Request[j][k] = 1'b0;
            end
        end
    end

/* Arbitros */
    genvar j;
    generate
        for (j = 0; j < N; j++) begin : gen_arbitro
            Arbitros #(.NUM_REQUEST(M)) u_arbitro (
                .Clk(Clk), .Reset(Reset), .Enable(Enable_Mux), .Request(Request[j]),

                .Grant(Grant[j]),.Grant_Valid(Grant_Valid[j]), .Grant_Index(Grant_Index[j])
            );
        end
    endgenerate

/* Pop de las in_FIFOs*/
    always_comb begin
        for (int k = 0; k < M; k++) begin
            Pop_in[k] = 1'b0;
            for (int n = 0; n < N; n++) begin
                if (Grant[n][k] == 1'b1)
                    Pop_in[k] = 1'b1;
            end
        end
    end

// Mux 
// la out_FIFO j recibe el dato de la in_FIFO ganadora */
    always_comb begin
        for (int n = 0; n < N; n++) begin
            Push_out[n] = Grant_Valid[n];
            Data_out[n] = Head_in[Grant_Index[n]][7:0];
        end
    end

/* FIFO_out: N out_FIFOs */
    generate
        for (j = 0; j < N; j++) begin : gen_fifo_out
            FiFo #(.Width(8), .Depth(DEPTH)) u_fifo (
                .Clk(Clk), .Reset(Reset), .Push(Push_out[j]), .Pop(Pop_out[j]), .DataInput(Data_out[j]),
                
                .DataOutput(Head_out[j]), .Full(Full_out[j]), .Empty(Empty_out[j])
            );
        end
    endgenerate

/* Flush FSM */
    Flush_FSM #(.N(N)) flush (
        .Clk(Clk), .Reset(Reset), .Start_Flush(Start_Flush), .Empty_out(Empty_out), .Head_out(Head_out), 
        .Tx_Ready(Tx_Ready),

        .Pop_out(Pop_out), .Tx_Data(Tx_Data), .Tx_Start(Tx_Start), .Flush_Busy(Flush_Busy)
    );

endmodule

