# Option direita, toque e segura

Status: accepted

A tomada começa e termina na Option direita. A mesma tecla aceita toque e segura. Toque é um aperto para começar e outro para terminar. Segura é manter a tecla apertada enquanto fala e soltar para encerrar. Menos de 300 ms é toque. 300 ms ou mais é segura. A pessoa pode trocar a tecla. Os dois modos vão com ela. A tecla nova usa a mesma permissão de monitoramento de entrada e começa a tomada como a Option direita.

## Opções consideradas

- Só toque, com fn + Espaço. É o padrão do Wispr Flow no Mac. Quem tem os dois instalados teria conflito, e a Option direita não briga com esse acorde.
- Só segura. Uma tomada em que a pessoa precisa das duas mãos, ou fala e mexe no teclado ao mesmo tempo, ficaria pior.
- Um ajuste que escolhe um modo só. A mesma tecla já distingue os dois gestos. Um seletor a mais não ajuda a começar a ditar.

## Consequências

- Distinguir a Option direita da esquerda pede monitoramento de entrada. Sem essa permissão, o atalho não começa a tomada. A tecla escolhida no lugar da Option direita usa a mesma permissão. Com ela concedida, essa tecla começa a tomada, em toque e em segura.
- A Option esquerda continua sendo Option do sistema. Acentos e menus que usam essa tecla não mudam.
- A Option direita também continua servindo de Option. Se outra tecla desce enquanto ela está apertada, a tomada some sem texto e sem aviso, e a tecla chega ao campo. Option direita mais seta continua pulando palavra.
- O controle do notch só faz toque. Não há como segurar aquele controle.

## Revisão

2026-11-04. O dono tirou o Monitoramento de entrada. A frase foi: pode remover a terceira linha, já que ela não é necessária. Nesta máquina, com a Acessibilidade concedida, a escuta do teclado já vale e o tap da Option direita é criado. O histórico acima fica. A permissão do atalho passa a ser a Acessibilidade.
