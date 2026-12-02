/**********************************************************************************************
    Sistema completo (PLL + UART + sincronizadores + core) por los pines serie, como la PC.
    Frame: start, 8 datos (LSB primero), paridad impar, 2 stop. 115200 baud.

    Caso 1 (mismo caso de uso de QSYS_Core_tb):
        E4                          habilita 4 in_FIFOs
        FF 02 00 CA x15             15 bytes CA: in_FIFO 2 -> out_FIFO 0
        F3 03 01 AA BB CC           in_FIFO 3 -> out_FIFO 1
        F5 01 01 CC BA AC AC AC     in_FIFO 1 -> out_FIFO 1
        F2 00 00 01 02              in_FIFO 0 -> out_FIFO 0
        F2 00 01 03 04              in_FIFO 0 -> out_FIFO 1
        55                          arbitros a jugar
        EE                          flush por TX
        Esperado: 01 CA 02 + 13 x CA (la out_FIFO 0 se llena y se pierde un CA),
                  luego CC AA BA BB 03 AC CC 04 AC AC
    Caso 2: F2 01 00 11 12, EE sin 55 -> no sale nada. Luego 55, EE -> 11 12
    Caso 3: E2, F1 03 00 31, F1 02 01 41, 55, EE -> 31 41 (src 3 cae en la in_FIFO 1)
    Caso 4: E0, las 16 in_FIFOs mandan un dato a la salida i % 8 -> cada arbitro atiende 2 colas
    Caso 5: 17 datos a la in_FIFO 4 (se ignora 1) y 20 datos a la out_FIFO 5 (se pierden 4)
    Los esperados salen del modelo de referencia del script de Python.
    Parameters:
        - M = 16, N = 8, DEPTH = 16 (el tamano real del sistema)
**********************************************************************************************/
`timescale 1ns / 1ps

module QSYS_UART_Top_tb;
    localparam M     = 16;
    localparam N     = 8;
    localparam DEPTH = 16;

    localparam CLKS_PER_BIT = 43;
    localparam BIT_TIME     = CLKS_PER_BIT * 200; // ns que dura un bit con el reloj de 5 MHz

    logic Clk = 1'b0;
    logic Reset;
    logic pin_rx;
    logic pin_tx;

    int Errors = 0;

    // solo para ver en las ondas: caso actual y cada byte en hex
    int Caso = 0;
    logic [7:0] Byte_Rx, Byte_Tx;
    int Num_Rx = 0;
    int Num_Tx = 0;

/* DUT */
    QSYS_UART_Top #(.M(M), .N(N), .DEPTH(DEPTH), .CLKS_PER_BIT(CLKS_PER_BIT)) dut (
        .Clk(Clk), .Reset(Reset), .pin_rx(pin_rx),

        .pin_tx(pin_tx)
    );

/* Reloj de 50 MHz de la tarjeta, los de 111 MHz y 5 MHz salen del PLL */
    always #10 Clk = ~Clk;

/* RX: manda un byte por pin_rx como lo manda la PC */
    task send_byte(input logic [7:0] b);
        Byte_Rx = b;
        Num_Rx++;
        pin_rx = 1'b0; // start
        #(BIT_TIME);
        for (int i = 0; i < 8; i++) begin
            pin_rx = b[i];
            #(BIT_TIME);
        end
        pin_rx = ~^b; // paridad impar
        #(BIT_TIME);
        pin_rx = 1'b1; // 2 stop
        #(BIT_TIME * 2);
    endtask

/* TX: lee los frames de pin_tx como los lee la PC */
    logic [7:0] Tx_Bytes [$]; // bytes que salieron por TX

    initial begin
        logic [7:0] b;
        forever begin
            @(negedge pin_tx);
            #(BIT_TIME / 2); // centro del bit de start
            for (int i = 0; i < 8; i++) begin
                #(BIT_TIME);
                b[i] = pin_tx;
            end
            #(BIT_TIME);
            if (pin_tx !== ~^b) begin
                $display("FAIL: paridad mala en el byte %h   (t = %0t)", b, $time);
                Errors++;
            end
            #(BIT_TIME); // primer bit de stop
            Tx_Bytes.push_back(b);
            Byte_Tx = b;
            Num_Tx++;
        end
    end

/* Manda EE, espera a que termine el flush y compara contra Expected */
    logic [7:0] Expected [$];

    task flush_and_check(input string name);
        send_byte(8'hEE);
        // cada frame dura 12 bits, se deja 1 bit de mas por el handshake entre relojes
        #(BIT_TIME * 13 * (Expected.size() + 2));

        $display("--- %s ---", name);
        $write("Salio:    ");
        foreach (Tx_Bytes[k]) $write(" %h", Tx_Bytes[k]);
        $display("");
        $write("Esperado: ");
        foreach (Expected[k]) $write(" %h", Expected[k]);
        $display("");

        if (Tx_Bytes == Expected)
            $display("PASS");
        else begin
            $display("FAIL");
            Errors++;
        end
        Tx_Bytes.delete();
    endtask

/* Secuencia de casos */
    initial begin
        pin_rx = 1'b1;
        Reset  = 1'b0; 
        #1000;
        Reset  = 1'b1;
        #5000;

    // Caso 1: caso de uso de QSYS_Core_tb
        Caso = 1;
        Expected = '{8'h01, 8'hCA, 8'h02, 8'hCA, 8'hCA, 8'hCA, 8'hCA, 8'hCA,
                     8'hCA, 8'hCA, 8'hCA, 8'hCA, 8'hCA, 8'hCA, 8'hCA, 8'hCA,
                     8'hCC, 8'hAA, 8'hBA, 8'hBB, 8'h03, 8'hAC, 8'hCC, 8'h04,
                     8'hAC, 8'hAC};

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

    // 55: arbitros, EE: flush por TX
        send_byte(8'h55);
        flush_and_check("Caso 1: Round Robin con FIFOs llenas");

    // Caso 2: sin 55 los datos no pasan a las out_FIFOs
        Caso = 2;
        Expected = {};

    // F2 01 00 11 12
        send_byte(8'hF2); send_byte(8'h01); send_byte(8'h00);
        send_byte(8'h11); send_byte(8'h12);
        flush_and_check("Caso 2: flush sin 55");

        Expected = '{8'h11, 8'h12};
        send_byte(8'h55);
        flush_and_check("Caso 2: flush con 55");

    // Caso 3: con E2 el src se redirige a 2 in_FIFOs
        Caso = 3;
        Expected = '{8'h31, 8'h41};

    // E2: 2 in_FIFOs
        send_byte(8'hE2);

    // F1 03 00 31: src 3 cae en la in_FIFO 1
        send_byte(8'hF1); send_byte(8'h03); send_byte(8'h00);
        send_byte(8'h31);

    // F1 02 01 41: src 2 cae en la in_FIFO 0
        send_byte(8'hF1); send_byte(8'h02); send_byte(8'h01);
        send_byte(8'h41);

        send_byte(8'h55);
        flush_and_check("Caso 3: E2 redirige el src");

    // Caso 4: las 16 colas de entrada y las 8 salidas
    // el apuntador de cada arbitro sigue donde lo dejaron los casos anteriores
        Caso = 4;
        Expected = '{8'h88, 8'h80, 8'h81, 8'h89, 8'h82, 8'h8A, 8'h83, 8'h8B,
                     8'h84, 8'h8C, 8'h85, 8'h8D, 8'h86, 8'h8E, 8'h87, 8'h8F};

    // E0: todas las in_FIFOs
        send_byte(8'hE0);

    // F1 i (i % 8) 8i: la in_FIFO i manda un dato a la out_FIFO i % 8
        for (int i = 0; i < M; i++) begin
            send_byte(8'hF1); send_byte(i); send_byte(i % N);
            send_byte(8'h80 + i);
        end

        send_byte(8'h55);
        flush_and_check("Caso 4: 16 colas y 8 arbitros");

    // Caso 5: FIFOs de entrada y de salida llenas
        Caso = 5;
        Expected = '{8'h40, 8'h41, 8'h42, 8'h43, 8'h44, 8'h45, 8'h46, 8'h47,
                     8'h48, 8'h49, 8'h4A, 8'h4B, 8'h4C, 8'h4D, 8'h4E, 8'h4F,
                     8'h60, 8'h70, 8'h61, 8'h71, 8'h62, 8'h72, 8'h63, 8'h73,
                     8'h64, 8'h74, 8'h65, 8'h75, 8'h66, 8'h76, 8'h67, 8'h77};

    // 17 datos a la in_FIFO 4: el 0x50 ya no cabe y se ignora
        send_byte(8'hFF); send_byte(8'h04); send_byte(8'h04);
        for (int k = 0; k < 15; k++) send_byte(8'h40 + k);
        send_byte(8'hF2); send_byte(8'h04); send_byte(8'h04);
        send_byte(8'h4F); send_byte(8'h50);

    // 10 + 10 datos a la out_FIFO 5: entran 16 y los ultimos 4 se pierden
        send_byte(8'hFA); send_byte(8'h05); send_byte(8'h05);
        for (int k = 0; k < 10; k++) send_byte(8'h60 + k);
        send_byte(8'hFA); send_byte(8'h06); send_byte(8'h05);
        for (int k = 0; k < 10; k++) send_byte(8'h70 + k);

        send_byte(8'h55);
        flush_and_check("Caso 5: FIFOs llenas");

    // Resultado
        if (Errors == 0)
            $display("=== TEST PASS ===");
        else
            $display("=== TEST FAIL (%0d errores) ===", Errors);

        $stop;
    end

endmodule