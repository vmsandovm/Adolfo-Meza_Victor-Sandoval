/**********************************************************************************************
    Secuencia (bytes por RX):
        E4                          habilita 4 in_FIFOs
        FF 02 00 CA x15             15 bytes CA: in_FIFO 2 -> out_FIFO 0
        F3 03 01 AA BB CC           in_FIFO 3 -> out_FIFO 1
        F5 01 01 CC BA AC AC AC     in_FIFO 1 -> out_FIFO 1
        F2 00 00 01 02              in_FIFO 0 -> out_FIFO 0
        F2 00 01 03 04              in_FIFO 0 -> out_FIFO 1
        55                          arbitros a jugar
        EE                          flush por TX
    Salida esperada por TX: 01 CA 02 CA CA CA CA CA CC AA BA BB 03 AC CC 04
    Parameters:
        - M = 4, N = 2, DEPTH = 8
**********************************************************************************************/
`timescale 1ns / 1ps

module QSYS_Core_tb;
    localparam M     = 8;
    localparam N     = 16;
    localparam DEPTH = 8;

    localparam GAP       = 50;      // ciclos entre bytes de RX
    localparam TX_CYCLES = 20;      // ciclos que tarda la UART falsa en mandar un byte

    logic Clk = 1'b0;
    logic Reset;
    logic [7:0] Rx_Data;
    logic Rx_Valid;
    logic Tx_Ready;

    logic [7:0] Tx_Data;
    logic Tx_Start;
    logic Flush_Busy;

/* DUT */
    QSYS_Core #(.M(M), .N(N), .DEPTH(DEPTH)) dut (
        .Clk(Clk), .Reset(Reset), .Rx_Data(Rx_Data), .Rx_Valid(Rx_Valid), .Tx_Ready(Tx_Ready),

        .Tx_Data(Tx_Data), .Tx_Start(Tx_Start), .Flush_Busy(Flush_Busy)
    );

/* Reloj de ~111 MHz (periodo 9 ns) */
    always #4.5 Clk = ~Clk;

/* RX: manda un byte como si viniera de la UART (pulso de 1 ciclo en Rx_Valid) */
    task send_byte(input logic [7:0] b);
        @(posedge Clk); #1;
        Rx_Data  = b;
        Rx_Valid = 1'b1;
        @(posedge Clk); #1;
        Rx_Valid = 1'b0;
        repeat (GAP) @(posedge Clk);
    endtask

/* TX: UART falsa */
    logic [7:0] Tx_Bytes [$];       // bytes que salieron por TX
    logic Tx_Busy = 1'b0;

    assign Tx_Ready = !Tx_Busy;

    initial begin
        forever begin
            @(posedge Clk);
            if ((Tx_Start == 1'b1) && (Tx_Busy == 1'b0)) begin
                #1;
                Tx_Busy = 1'b1;                 // acepta el byte
                Tx_Bytes.push_back(Tx_Data);
                $display("TX: %h   (t = %0t)", Tx_Data, $time);
                repeat (TX_CYCLES) @(posedge Clk);
                #1;
                Tx_Busy = 1'b0;                 // termino el frame
            end
        end
    end

/* Secuencia del caso de uso */
    logic [7:0] Expected [$];

    initial begin
        Expected = '{8'h01, 8'hCA, 8'h02, 8'hCA, 8'hCA, 8'hCA, 8'hCA, 8'hCA,
                     8'hCC, 8'hAA, 8'hBA, 8'hBB, 8'h03, 8'hAC, 8'hCC, 8'h04};

        Reset    = 1'b1;
        Rx_Data  = 8'h00;
        Rx_Valid = 1'b0;
        repeat (3) @(posedge Clk);
        #1 Reset = 1'b0;

    // E4: 4 in_FIFOs
        send_byte(8'hE4);

    // FF 02 00 + 15 x CA
        send_byte(8'hFF); send_byte(8'h02); send_byte(8'h00);
        repeat (15) send_byte(8'hCA);

    // F3 03 01 AA BB CC
        send_byte(8'hF3); send_byte(8'h03); send_byte(8'h01);
        send_byte(8'hAA); send_byte(8'hBB); send_byte(8'hCC);

    // F5 01 01 CC BA AC AC AC
        send_byte(8'hF5); send_byte(8'h01); send_byte(8'h01);
        send_byte(8'hCC); send_byte(8'hBA); send_byte(8'hAC); send_byte(8'hAC); send_byte(8'hAC);

    // F2 00 00 01 02
        send_byte(8'hF2); send_byte(8'h00); send_byte(8'h00);
        send_byte(8'h01); send_byte(8'h02);

    // F2 00 01 03 04
        send_byte(8'hF2); send_byte(8'h00); send_byte(8'h01);
        send_byte(8'h03); send_byte(8'h04);

    // 55: arbitros
        send_byte(8'h55);

    // EE: flush por TX
        send_byte(8'hEE);
        wait (Flush_Busy == 1'b0);
        repeat (10) @(posedge Clk);

    // Resultado
        $write("Salio:    ");
        foreach (Tx_Bytes[k]) $write(" %h", Tx_Bytes[k]);
        $display("");
        $write("Esperado: ");
        foreach (Expected[k]) $write(" %h", Expected[k]);
        $display("");

        if (Tx_Bytes == Expected)
            $display("=== TEST PASS ===");
        else
            $display("=== TEST FAIL ===");

        $stop;
    end

endmodule