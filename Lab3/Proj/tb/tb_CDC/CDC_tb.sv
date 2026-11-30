/**********************************************************************************************
                         ITESO
Module: CDC_tb
Description:
    Testbench de los sincronizadores (Reset_Sync, Bit_Sync y Pulse_Sync), conectados igual que
    en el top: clk_uart de 5 MHz y clk_core de ~111 MHz.
        Caso 1: Reset_Sync. El reset ya esta aplicado antes del primer flanco de clk_uart y
                se libera sincronizado en los dos dominios.
        Caso 2: Bit_Sync de UART a core (ready -> tx_ready), subida y bajada.
        Caso 3: Bit_Sync de core a UART (tx_start -> tx_send), subida y bajada.
        Caso 4: Pulse_Sync. 20 pulsos de 1 ciclo de clk_uart en received deben dar 20
                pulsos de 1 ciclo de clk_core en rx_valid.
    Al final imprime TEST PASS o TEST FAIL con el numero de errores.
    Owner: Adolfo Meza
    Date: 25/11/2026
**********************************************************************************************/
`timescale 1ns/1ps

module CDC_tb;

    logic clk_uart = 1'b0;
    logic clk_core = 1'b0;

    always #100 clk_uart = ~clk_uart; // 5 MHz
    always #4.5 clk_core = ~clk_core; // 111 MHz

    logic rst;
    logic rst_uart, rst_core;   //reset ya sincronizado a cada reloj

    logic received, rx_valid;   //pulso: UART -> core
    logic ready, tx_ready;      //nivel: UART -> core
    logic tx_start, tx_send;    //nivel: core -> UART

    int errors      = 0;
    int pulses_seen = 0;

    Reset_Sync reset_sync_uart (
        .clk(clk_uart), .rst_async(rst), .locked(1'b1), .rst_sync(rst_uart)
    );

    Reset_Sync reset_sync_core (
        .clk(clk_core), .rst_async(rst), .locked(1'b1), .rst_sync(rst_core)
    );

    Pulse_Sync rx_valid_sync (
        .clk_src(clk_uart), .rst_src(rst_uart),
        .clk_dst(clk_core), .rst_dst(rst_core),
        .pulse_in(received), .pulse_out(rx_valid)
    );

    Bit_Sync tx_ready_sync (
        .clk_src(clk_uart), .rst_src(rst_uart),
        .clk_dst(clk_core), .rst_dst(rst_core),
        .d(ready), .q(tx_ready)
    );

    Bit_Sync tx_start_sync (
        .clk_src(clk_core), .rst_src(rst_core),
        .clk_dst(clk_uart), .rst_dst(rst_uart),
        .d(tx_start), .q(tx_send)
    );

    //3 ciclos del reloj lento alcanzan para cualquier cruce
    task wait_sync();
        repeat (3) @(posedge clk_uart);
        #1;
    endtask

    task check(input logic value, input logic expected, input string name);
        if (value !== expected) begin
            $display("FAIL t=%0t  %s=%b  esperado=%b", $time, name, value, expected);
            errors++;
        end
        else
            $display("PASS t=%0t  %s=%b", $time, name, value);
    endtask

    //cuenta cuantos ciclos de clk_core estuvo rx_valid en 1
    always @(posedge clk_core) begin
        if (rx_valid == 1'b1)
            pulses_seen++;
    end
    
    initial begin
        received = 1'b0;
        ready    = 1'b0;
        tx_start = 1'b0;
        rst      = 1'b0;

        $display("--- Caso 1: Reset_Sync ---");
        //clk_uart todavia no ha tenido ningun flanco y el reset ya debe estar aplicado
        #50;
        check(rst_uart, 1'b0, "rst_uart");
        check(rst_core, 1'b0, "rst_core");
        rst = 1'b1;
        wait_sync();
        check(rst_uart, 1'b1, "rst_uart");
        check(rst_core, 1'b1, "rst_core");

        $display("--- Caso 2: Bit_Sync de UART a core ---");
        ready = 1'b1;
        wait_sync();
        check(tx_ready, 1'b1, "tx_ready");
        ready = 1'b0;
        wait_sync();
        check(tx_ready, 1'b0, "tx_ready");

        $display("--- Caso 3: Bit_Sync de core a UART ---");
        tx_start = 1'b1;
        wait_sync();
        check(tx_send, 1'b1, "tx_send");
        tx_start = 1'b0;
        wait_sync();
        check(tx_send, 1'b0, "tx_send");

        $display("--- Caso 4: Pulse_Sync ---");
        //20 pulsos de 1 ciclo de clk_uart, cada uno debe dar 1 solo ciclo de rx_valid
        repeat (20) begin
            @(negedge clk_uart);
            received = 1'b1;
            @(negedge clk_uart);
            received = 1'b0;
        end
        wait_sync();
        if (pulses_seen != 20) begin
            $display("FAIL rx_valid: %0d pulsos, esperado=20", pulses_seen);
            errors++;
        end
        else
            $display("PASS rx_valid: %0d pulsos", pulses_seen);

        if (errors == 0)
            $display("TEST PASS");
        else
            $display("TEST FAIL (%0d errores)", errors);
        $stop;
    end

endmodule