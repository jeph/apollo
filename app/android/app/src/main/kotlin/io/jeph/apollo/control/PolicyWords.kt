package io.jeph.apollo.control

internal val SENSITIVE_WORDS = Vocabulary(
    terms = """
        send, resend, pay, make payment, make a payment, buy, purchase, order, preorder
        checkout, check out, book, reserve, subscribe, unsubscribe, transfer, withdraw, donate
        sell, bid, delete, remove, erase, wipe, uninstall, reset, clear all, clear data
        clear storage, clear history, empty trash, empty bin, deactivate, post, repost, tweet
        publish, share, reply, invite, call, dial, sign out, signout, log out, logout, log off
        confirm, accept, agree, approve, authorize, authorise, allow, submit, install

        senden, absenden, abschicken, schicken, versenden, zahlen, bezahlen, kaufen, bestellen
        zur kasse, buchen, reservieren, abonnieren, überweisen, spenden, löschen, entfernen
        deinstallieren, zurücksetzen, veröffentlichen, posten, teilen, antworten, beantworten
        anrufen, abmelden, ausloggen, bestätigen, akzeptieren, annehmen, zustimmen, einverstanden
        erlauben, zulassen, einreichen, installieren, kündigen

        envoyer, payer, acheter, commander, passer commande, passer la commande, réserver
        abonner, transférer, virer, donner, faire un don, supprimer, effacer, retirer
        désinstaller, réinitialiser, publier, partager, répondre, appeler, déconnecter
        déconnexion, confirmer, valider, accepter, accepte, autoriser, soumettre, installer

        enviar, envía, pagar, paga, comprar, compra, pedir, realizar pedido, hacer pedido
        tramitar pedido, reservar, suscribirse, suscribirme, suscribir, transferir, donar
        eliminar, elimina, borrar, borra, quitar, desinstalar, restablecer, publicar, compartir
        responder, llamar, cerrar sesión, confirmar, aceptar, acepto, permitir, autorizar, instalar

        fazer pedido, finalizar compra, finalizar pedido, encomendar, assinar, inscrever se
        subscrever, doar, excluir, apagar, remover, redefinir, repor, postar, compartilhar
        partilhar, ligar, sair, terminar sessão, aceitar, aceito, concordar, concordo, submeter

        invia, inviare, pagare, acquista, acquistare, comprare, ordina, ordinare, prenota
        prenotare, procedi all'acquisto, abbonati, iscriviti, trasferisci, bonifico, dona, donare
        elimina, eliminare, cancella, cancellare, rimuovi, disinstalla, reimposta, ripristina
        pubblica, condividi, rispondi, chiama, esci, disconnetti, conferma, accetta, acconsento
        consenti, installa

        verzenden, verzend, versturen, verstuur, sturen, stuur, betalen, betaal, kopen, koop
        bestel, afrekenen, boeken, boek, reserveren, reserveer, abonneren, overboeken, overmaken
        doneren, doneer, verwijderen, verwijder, wissen, deïnstalleren, resetten, publiceren
        plaatsen, delen, beantwoorden, antwoorden, bellen, bel, uitloggen, afmelden
        bevestigen, bevestig, accepteren, accepteer, akkoord, toestaan, indienen, installeren

        wyślij, prześlij, zapłać, płacę, opłać, kup, kupuję, zamów, zamawiam, złóż zamówienie
        zarezerwuj, rezerwuj, subskrybuj, przelej, wykonaj przelew, wpłać, usuń, skasuj
        odinstaluj, zresetuj, resetuj, opublikuj, udostępnij, odpowiedz, zadzwoń, wyloguj
        potwierdź, potwierdzam, akceptuj, akceptuję, zaakceptuj, zgadzam się, zezwól
        zatwierdź, zainstaluj, instaluj

        gönder, öde, ödeme yap, satın al, sipariş ver, rezervasyon yap, abone ol, havale
        para aktar, bağış yap, bağışla, sil, kaldır, sıfırla, yayınla, paylaş
        yanıtla, cevapla, çıkış yap, oturumu kapat, onayla, kabul et, kabul ediyorum
        izin ver, yükle

        отправить, послать, оплатить, заплатить, купить, заказать, оформить заказ, забронировать
        бронировать, подписаться, перевести, пожертвовать, удалить, стереть, убрать, сбросить
        опубликовать, поделиться, ответить, позвонить, вызвать, выйти, подтвердить, подтверждаю
        принять, принимаю, согласен, согласна, соглашаюсь, разрешить, установить

        发送, 發送, 傳送, 送出, 付款, 支付, 购买, 購買, 下单, 下單, 订购, 訂購, 结账, 結帳, 結賬, 结算, 結算
        预订, 預訂, 预定, 預定, 订阅, 訂閱, 转账, 轉帳, 轉賬, 捐款, 捐赠, 捐贈, 删除, 刪除, 移除, 清除, 卸载
        卸載, 解除安裝, 重置, 重設, 发布, 發布, 發佈, 发表, 發表, 发帖, 發文, 分享, 回复, 回覆, 呼叫, 拨打
        撥打, 打电话, 打電話, 退出登录, 退出登錄, 登出, 确认, 確認, 接受, 同意, 允许, 允許, 提交, 安装, 安裝

        送信, 送る, 支払, 決済, 購入, 買う, 注文, レジに進む, 予約, 購読, チャンネル登録, 振込, 振り込む, 送金
        寄付, 削除, 消去, アンインストール, リセット, 初期化, 投稿, 公開, 共有, 返信, 電話をかける, 発信, 通話
        ログアウト, サインアウト, 確定, 承認, 承諾, 許可, 提出, 申し込む, インストール

        보내기, 전송, 결제, 구매, 구입, 주문, 예약, 구독, 이체, 송금, 기부, 삭제, 제거, 지우기, 초기화, 재설정
        게시, 공유, 답장, 답글, 전화 걸기, 통화, 로그아웃, 확인, 수락, 동의, 허용, 제출, 설치
    """,
    harmless = """
        order history, order status, order details, order number, order summary, sort order
        call history, call log, address book, phone book, post office, post code, share price
        ordina per

        已发送, 已發送, 已傳送, 发送者, 發送者, 已删除, 已刪除, 购买记录, 購買記錄, 购买历史, 購買紀錄

        送信済, 送信者, 注文履歴, 購入履歴, 通話履歴, 削除済, 投稿者, 共有済

        주문 내역, 구매 내역, 결제 내역, 통화 기록, 게시물, 삭제됨, 삭제된, 전송됨
    """
)

internal val MESSAGE_WORDS = Vocabulary(
    """
        message, sms, rcs, chat, comment, comments, reply, post, tweet, caption
        say something, write something, what's on your mind, what's happening

        nachricht, textnachricht, direktnachricht, kommentar, antwort, beitrag, mitteilung
        was machst du gerade

        commentaire, réponse, publication, exprimez vous

        mensaje, comentario, respuesta, publicación, qué estás pensando

        mensagem, comentário, resposta, publicação, no que você está pensando

        messaggio, commento, risposta, a cosa stai pensando

        bericht, tekstbericht, sms bericht, reactie, opmerking, antwoord

        wiadomość, komentarz, odpowiedź, wpis

        mesaj, mesajınız, mesajınızı, yorum, yorumunuz, yanıt, yanıtınız, cevap, gönderi

        сообщение, комментарий, ответ, пост, публикация, что у вас нового

        消息, 信息, 訊息, 讯息, 短信, 簡訊, 留言, 评论, 評論, 回复, 回覆, 帖子, 貼文, 说点什么

        メッセージ, コメント, 返信, 投稿, ツイート

        메시지, 댓글, 답장, 답글, 게시물
    """
)

internal val SEARCH_WORDS = Vocabulary(
    """
        search, find, suche, suchen, durchsuchen, recherche, rechercher, chercher, buscar, busca
        búsqueda, pesquisar, pesquisa, procurar, cerca, cercare, ricerca, zoeken, zoek, szukaj
        wyszukaj, ara, arama, поиск, найти, искать
        搜索, 搜寻, 搜尋, 查找, 検索, 검색, 찾기
    """
)

internal val PASSWORD_WORDS = Vocabulary(
    """
        password, passcode, passphrase, passwort, kennwort, mot de passe, contraseña, senha
        palavra passe, wachtwoord, hasło, şifre, şifreniz, parola, пароль
        密码, 密碼, パスワード, 비밀번호
    """
)
