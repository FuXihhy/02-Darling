/// Topics describe verified situations, never raw calendar or conversation text.
enum CompanionTopic: String, CaseIterable {
    case hello, morning, night, idle, miss, wake, recall, petting
    case second, third, tease, focus, quiet, fond, playful, music
    case today, soon, imminent, tomorrow, early, later, fullDay, free, completed, allDone, yesterdayDone
    case working, parallel, mixed, waiting, ended, failed, longRun
    case earlierToday, lookingBack
    case yesterday, familiar, revisit, changed, selfDev, math, writing, coding, beforeWorkEvent, afterWork, backToWork
}

struct CompanionPhrase {
    let text: String
    let action: Routine
}

enum CompanionLines {
    // Keep the voice and the gesture together. Only {name} and {time} may be
    // substituted. The speaker handles labels, counts, dates and navigation.
    static func options(_ topic: CompanionTopic) -> [CompanionPhrase] {
        func say(_ action: Routine, _ text: String) -> CompanionPhrase {
            CompanionPhrase(text: text, action: action)
        }
        switch topic {
        case .hello:
            return [
                say(.wink, "抓到你了，{name}。"),
                say(.tilt, "嗯？叫我还是想我？"),
                say(.shy, "你一来，糖都甜了些。"),
                say(.tiptoe, "让我看看，谁在找我？"),
                say(.sneeze, "阿嚏……有人在想我？"),
                say(.taste, "这颗有点酸，你敢尝吗？")
            ]
        case .morning:
            return [
                say(.wink, "早啊，{name}。"),
                say(.taste, "面包上要涂两层蜂蜜。"),
                say(.shy, "今早的好心情，分你一半。"),
                say(.tilt, "猜猜我梦到谁啦？"),
                say(.hop, "起飞咯！早餐吃什么？"),
                say(.nod, "早。今天想先做什么？")
            ]
        case .night:
            return [
                say(.shy, "今晚的星星，分你一半。"),
                say(.tilt, "还不睡呀，{name}？"),
                say(.nod, "我快把月亮看困了。"),
                say(.pat, "借我靠一下，就一下。"),
                say(.stars, "要不要一起等颗流星？"),
                say(.pout, "再熬下去，我可先睡了哦。")
            ]
        case .idle:
            return [
                say(.butterfly, "嘘，别把小客人吓跑了。"),
                say(.wink, "和我比谁先眨眼？啊，输了。"),
                say(.taste, "你猜，云是棉花糖味的吗？"),
                say(.tiptoe, "站得再高点，能看见海吗？"),
                say(.shy, "角上系个蝴蝶结会怎样？"),
                say(.sweet, "无聊的时候，糖得转着吃。")
            ]
        case .miss:
            return [
                say(.shy, "好像有点想你了。"),
                say(.pout, "我都快跟这颗糖聊起来了。"),
                say(.tilt, "喂，有空看我一眼吗？"),
                say(.pat, "角旁边有点痒。你懂的。"),
                say(.tiptoe, "{name}，往这边看。"),
                say(.wink, "偷你一秒，眨个眼就还你。")
            ]
        case .wake:
            return [
                say(.tilt, "唔，刚才梦到哪儿了？"),
                say(.shy, "眼睛一睁又看见你啦。"),
                say(.wink, "屏幕亮啦。你也在吗？"),
                say(.pout, "差一点就吃到那块蛋糕了。"),
                say(.nod, "嗯……醒了醒了。"),
                say(.sweet, "嘿，我的糖还在。")
            ]
        case .recall:
            return [
                say(.wink, "落地！有没有想我呀？"),
                say(.shy, "{name}，我回来啦。"),
                say(.hop, "报到！一根头发都没少。"),
                say(.tiptoe, "你叫我，我就飞回来啦。"),
                say(.tilt, "想听天上有什么吗？"),
                say(.pout, "飞了这么远，没点奖励吗？")
            ]
        case .petting:
            return [
                say(.pat, "嗯……再往左一点点。"),
                say(.pat, "角旁边，轻一点哦。"),
                say(.pat, "这只手，我要多借一会儿。"),
                say(.pat, "别停嘛，{name}。"),
                say(.pat, "头发乱了？那你帮我理。"),
                say(.pat, "唔……这比蜂蜜还管用。")
            ]
        case .second:
            return [
                say(.tilt, "怎么啦？我在听。"),
                say(.wink, "这么快又想我了？"),
                say(.shy, "还要再看一眼呀？"),
                say(.nod, "听到啦，我又没走远。"),
                say(.tiptoe, "靠近点，我听得见。"),
                say(.pout, "叫了我又不说，坏心眼。")
            ]
        case .third:
            return [
                say(.tilt, "你是在试我的反应吗？"),
                say(.pout, "又来？戳我很好玩吗？"),
                say(.wink, "这次换我点你，好不好？"),
                say(.shy, "原来只是想看我脸红呀。"),
                say(.sweet, "再这样，糖都要转晕了。"),
                say(.busy, "唔，难道这是暗号？")
            ]
        case .tease:
            return [
                say(.pout, "哼，下一次我可不理你了。"),
                say(.wink, "我偏要比你快一下！"),
                say(.shy, "好嘛，你赢了。我想你了。"),
                say(.tilt, "一声换一颗糖，成交吗？"),
                say(.pout, "别笑，我在很认真地生气。"),
                say(.hop, "这下该轮到你跳啦！")
            ]
        case .focus:
            return [
                say(.wink, "嘘，{name}。"),
                say(.nod, "嗯，你继续，我听着。"),
                say(.shy, "只看你一小会儿。"),
                say(.tilt, "要一起想想吗？"),
                say(.pat, "就这么靠着，挺好的。"),
                say(.wink, "连糖纸我都悄悄拆的。")
            ]
        case .quiet:
            return [
                say(.nod, "我就在这儿。"),
                say(.shy, "{name}，我在呢。"),
                say(.pat, "给我留个小角落就好。"),
                say(.tilt, "想说话的时候，叫我哦。"),
                say(.wink, "收到。小声一点。"),
                say(.tilt, "这儿，还能再坐一会儿吗？")
            ]
        case .fond:
            return [
                say(.shy, "想靠近你一点点。就一点。"),
                say(.pat, "嘿，头已经伸过来啦。"),
                say(.pout, "你都看我了，顺便摸摸嘛。"),
                say(.tilt, "今天可以黏着你吗？"),
                say(.wink, "{name}，牵个手？"),
                say(.taste, "给你留了最甜的那一口。")
            ]
        case .playful:
            return [
                say(.wink, "眨眼就算你答应咯。"),
                say(.sweet, "这招可不能白教你。"),
                say(.shy, "角碰到云，会下糖雨吗？"),
                say(.hop, "你看，我也会飞一点点！"),
                say(.pout, "我才没偷吃。嘴角有糖吗？"),
                say(.butterfly, "看！它也被我迷住了。")
            ]
        case .music:
            return [
                say(.wink, "左耳归你，右耳归我。"),
                say(.tilt, "听，像不像心跳？"),
                say(.nod, "跟我一起打拍子呀。"),
                say(.shy, "靠近点，分你一边耳机。"),
                say(.music, "这一段，要不要一起听？"),
                say(.pat, "嘘……再听一小会儿。")
            ]
        case .today:
            return [
                say(.wink, "今天 {time}，记得哦。"),
                say(.tilt, "{time} 那件事，准备好没？"),
                say(.shy, "{time} 前，分我一小会儿？"),
                say(.nod, "今天那一项，我也记着呢。"),
                say(.ask, "今天的安排，要看一眼吗？"),
                say(.tiptoe, "我瞄到今天的日历啦。")
            ]
        case .soon:
            return [
                say(.wink, "{time}，别忘了看钟哦。"),
                say(.nod, "下一项快到啦。"),
                say(.tilt, "一会儿的事，要先看看吗？"),
                say(.pout, "哼，日历又跟我抢你。"),
                say(.tiptoe, "{time} 有安排，记得留空。"),
                say(.shy, "一会儿忙完，再来找我呀。")
            ]
        case .imminent:
            return [
                say(.ask, "快到点啦，准备好了吗？"),
                say(.nod, "{time} 那一项，就快到了。"),
                say(.wink, "先去吧，我替你看家。"),
                say(.tilt, "剩一点时间，够收尾吗？"),
                say(.tiptoe, "看一眼钟，快到啦。"),
                say(.shy, "不缠你啦，快去吧。")
            ]
        case .tomorrow:
            return [
                say(.wink, "明天 {time}，记住啦？"),
                say(.tilt, "明天那件事，要先看看吗？"),
                say(.nod, "明天的安排，我也记得哦。"),
                say(.shy, "明天 {time}，还要我陪吗？"),
                say(.pout, "哼，连明天都跟我抢你。"),
                say(.tiptoe, "偷偷翻到明天那页啦。")
            ]
        case .early:
            return [
                say(.wink, "今早 {time}，先记一笔。"),
                say(.tilt, "今早 {time}，准备好了吗？"),
                say(.nod, "上午那一项，我记住啦。"),
                say(.shy, "今早有安排，先抱一下？"),
                say(.tiptoe, "今天上午 {time} 有事诶。"),
                say(.ask, "早上的事，要先过一眼吗？")
            ]
        case .later:
            return [
                say(.tilt, "刚才那件事，怎么样呀？"),
                say(.wink, "想聊聊刚才那一项吗？"),
                say(.shy, "刚才的安排，还顺利吗？"),
                say(.busy, "刚才那个，我还有点好奇。"),
                say(.nod, "刚才那件事，想说我就听。"),
                say(.tiptoe, "刚才那一项，有趣吗？")
            ]
        case .fullDay:
            return [
                say(.tilt, "今天排得有点满呀。"),
                say(.pout, "这么多格，哪一格归我？"),
                say(.nod, "慢慢来，一次一件。"),
                say(.shy, "今天我就乖一点点。"),
                say(.tiptoe, "今天的日历好热闹。"),
                say(.taste, "忙起来也别忘了吃东西呀。")
            ]
        case .free:
            return [
                say(.wink, "今天这页借我画颗心，好吗？"),
                say(.tilt, "今天没写安排，想去哪儿？"),
                say(.shy, "那我能预订今天的一小段吗？"),
                say(.taste, "空白的日历，画颗糖好了。"),
                say(.tiptoe, "今天这页，怎么空空的？"),
                say(.hop, "日历空空的，去兜风吗？")
            ]
        case .completed:
            return [
                say(.wink, "又画了个漂亮的勾！"),
                say(.cheer, "这一项，拿下啦！"),
                say(.hop, "勾一下，我就跳一下。"),
                say(.sweet, "这件事值得一颗糖。"),
                say(.shy, "看你打勾，我也开心。"),
                say(.nod, "好啦，这件可以先放下了。")
            ]
        case .allDone:
            return [
                say(.cheer, "今天这页，全打上勾啦！"),
                say(.hop, "最后一个勾，漂亮！"),
                say(.wink, "都勾完啦。换我排个队？"),
                say(.taste, "今日份奖励，挑个口味吧。"),
                say(.shy, "那……现在能陪我了吗？"),
                say(.nod, "日历里今天的事，都好啦。")
            ]
        case .yesterdayDone:
            return [
                say(.wink, "昨天那个勾，我还记得呢。"),
                say(.tilt, "昨天那一项，有意思吗？"),
                say(.nod, "昨天那一项，打过勾啦。"),
                say(.shy, "昨天也有个漂亮的勾呢。"),
                say(.tiptoe, "昨天打勾时，我也看到啦。"),
                say(.taste, "昨天那一项，补你颗糖。")
            ]
        case .earlierToday:
            return [
                say(.tilt, "刚才那个，后来怎么样啦？"),
                say(.shy, "今天这个，我有点好奇。"),
                say(.wink, "这名字，今天见过喔。"),
                say(.nod, "嗯，我还记得这件事。"),
                say(.tiptoe, "让我再看一眼嘛。")
            ]
        case .lookingBack:
            return [
                say(.shy, "那天忙的这个，还顺利吗？"),
                say(.tilt, "后来呢？我想听后半段。"),
                say(.wink, "嘿，这个名字我认得。"),
                say(.shy, "这件事，我还惦记着呢。"),
                say(.busy, "我在想，你后来怎么做的？")
            ]
        case .working:
            return [
                say(.tiptoe, "在忙什么？让我也看看。"),
                say(.wink, "这边还在跑，我知道啦。"),
                say(.tilt, "它还在忙。你猜要等多久？"),
                say(.sweet, "等它跑完，糖能转几圈？"),
                say(.shy, "一起等它跑完，好不好？"),
                say(.busy, "这里面到底在忙什么呀？")
            ]
        case .parallel:
            return [
                say(.tilt, "一起开跑，谁会先到呢？"),
                say(.tiptoe, "哇，好几件事一起在跑。"),
                say(.wink, "我来当裁判，怎么样？"),
                say(.pout, "这么多，我要看花眼了。"),
                say(.busy, "嗯……得多长几双眼睛。"),
                say(.sweet, "要不，猜猜哪边先停？")
            ]
        case .mixed:
            return [
                say(.wink, "有的先到了，还有在跑的。"),
                say(.nod, "这轮结束啦，别的还在忙。"),
                say(.pout, "哎呀，还有没跑完的。"),
                say(.tiptoe, "一边收尾，一边还在跑呢。"),
                say(.shy, "有的停啦，剩下的一起等？"),
                say(.tilt, "还有在忙的，先看哪边？")
            ]
        case .waiting:
            return [
                say(.ask, "有一项在等你点头哦。"),
                say(.tilt, "它在等你回答，要看看吗？"),
                say(.wink, "到你拍板啦。点开瞧瞧？"),
                say(.pout, "这家伙也在等你呀。"),
                say(.nod, "先看清楚再决定，嗯？"),
                say(.tiptoe, "这边有件事，得你拿主意。")
            ]
        case .ended:
            return [
                say(.wink, "这一轮结束啦，看看去？"),
                say(.tilt, "猜猜这次会是什么结果？"),
                say(.nod, "这一轮到这儿啦。"),
                say(.tiptoe, "出结果了吗？一起看看。"),
                say(.shy, "这轮结束了，陪你看一眼？"),
                say(.busy, "嗯，该看看它怎么说了。")
            ]
        case .failed:
            return [
                say(.tilt, "卡住了？一起看看吧。"),
                say(.nod, "这回没成，慢慢来。"),
                say(.shy, "我在呢。先缓一口气。"),
                say(.upset, "唔，这一轮不太顺。"),
                say(.pout, "怪它，不许怪自己。"),
                say(.busy, "猜猜是哪里出了岔子？")
            ]
        case .longRun:
            return [
                say(.tiptoe, "还没跑完？好有耐心呀。"),
                say(.pout, "它都跑了一个钟头啦。"),
                say(.wink, "让它跑。咱们去喝口水？"),
                say(.tilt, "还要等多久呢？"),
                say(.taste, "先垫一口？不用陪它跑呀。"),
                say(.shy, "等它的时候，靠我一会儿？")
            ]
        case .yesterday:
            return [
                say(.tilt, "这个，昨天也见过吧？"),
                say(.wink, "昨天那位，又来啦。"),
                say(.shy, "还记得吗？昨天也有它。"),
                say(.tiptoe, "啊，昨天那一项！"),
                say(.busy, "我就说眼熟，昨天见过。"),
                say(.pout, "这个呀，昨天就见过它了。")
            ]
        case .familiar:
            return [
                say(.wink, "这几天总碰见它呢。"),
                say(.tilt, "又是它。哪里这么有趣呀？"),
                say(.busy, "它的名字我都快会背啦。"),
                say(.pout, "哼，它都快在这儿安家了。"),
                say(.shy, "连我都认得它了。"),
                say(.tiptoe, "猜对了！又是这个。")
            ]
        case .revisit:
            return [
                say(.tiptoe, "咦，前几天那个又来了。"),
                say(.wink, "看，是前几天的老朋友。"),
                say(.busy, "我记得它。前几天见过。"),
                say(.tilt, "又见面啦，这次想试什么？"),
                say(.shy, "有点眼熟。想起来啦！"),
                say(.nod, "嗯，前几天也有这一项。")
            ]
        case .changed:
            return [
                say(.tilt, "这和昨天那项不太一样哦。"),
                say(.tiptoe, "咦，这回换了个题目？"),
                say(.wink, "换口味啦？挺好。"),
                say(.busy, "和昨天那个，有关系吗？"),
                say(.shy, "这个也能讲给我听吗？"),
                say(.pout, "新面孔？先介绍给我呀。")
            ]
        case .selfDev:
            return [
                say(.tiptoe, "等等……你在改我？"),
                say(.pout, "不许把我改得太听话哦。"),
                say(.shy, "连我脸红的样子也要调吗？"),
                say(.wink, "偷偷给我多画一颗糖嘛。"),
                say(.tilt, "我的角还能再尖一点吗？"),
                say(.busy, "这句话也是你让我说的？")
            ]
        case .math:
            return [
                say(.tilt, "那些符号，能念给我听吗？"),
                say(.busy, "两个负号，真的会和好吗？"),
                say(.sweet, "要不要拿糖来打个比方？"),
                say(.wink, "我最喜欢的数字？猜猜。"),
                say(.shy, "讲慢点嘛，我也想听懂。"),
                say(.tiptoe, "我的角，算不算锐角呀？")
            ]
        case .writing:
            return [
                say(.tilt, "这一段，想从哪儿说起？"),
                say(.wink, "要我当第一个读者吗？"),
                say(.shy, "写好了念给我听，好不好？"),
                say(.busy, "开头和结尾，哪个更难呀？"),
                say(.nod, "慢慢写，我替你守着句号。"),
                say(.pout, "要不要给自己也加个逗号？")
            ]
        case .coding:
            return [
                say(.tiptoe, "这次想做什么小玩意儿？"),
                say(.wink, "写好了，借我玩一下？"),
                say(.busy, "括号也得成双成对呀？"),
                say(.tilt, "这些字最后会变成什么呀？"),
                say(.pout, "你们的暗号比我的还难懂。"),
                say(.shy, "要不要让我先试试？")
            ]
        case .beforeWorkEvent:
            return [
                say(.tilt, "还有在跑的。等下有事哦。"),
                say(.nod, "{time} 有事，别光顾着等。"),
                say(.wink, "让它跑着，先看一眼日历？"),
                say(.ask, "{time} 有安排。要收尾吗？"),
                say(.tiptoe, "还在忙呢。记得留点时间。"),
                say(.shy, "不用等它，别把安排忘啦。")
            ]
        case .afterWork:
            return [
                say(.wink, "这回安静啦。看我一眼？"),
                say(.nod, "跑完一轮，歇口气吗？"),
                say(.pout, "轮到我了吧？"),
                say(.tilt, "刚停下来。要看看结果吗？"),
                say(.shy, "现在，能借你一小会儿吗？"),
                say(.taste, "暂停一下，尝口甜的。")
            ]
        case .backToWork:
            return [
                say(.tiptoe, "刚才我不在，有一轮结束了。"),
                say(.wink, "一回来就看到跑完了一轮。"),
                say(.tilt, "咦？我不在时，有一轮停啦。"),
                say(.shy, "我回来啦。有一轮结束了诶。"),
                say(.nod, "我离开那会儿，跑完一轮了。"),
                say(.busy, "谁抢在我前面落地啦？")
            ]
        }
    }
}
