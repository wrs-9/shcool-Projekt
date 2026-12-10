-- phpMyAdmin SQL Dump
-- version 5.2.3
-- https://www.phpmyadmin.net/
--
-- مضيف: 127.0.0.1
-- وقت الجيل: 09 ديسمبر 2026 الساعة 11:24
-- إصدار الخادم: 10.11.16-MariaDB
-- نسخة PHP: 8.3.36

SET SQL_MODE = "NO_AUTO_VALUE_ON_ZERO";
START TRANSACTION;
SET time_zone = "+00:00";


/*!40101 SET @OLD_CHARACTER_SET_CLIENT=@@CHARACTER_SET_CLIENT */;
/*!40101 SET @OLD_CHARACTER_SET_RESULTS=@@CHARACTER_SET_RESULTS */;
/*!40101 SET @OLD_COLLATION_CONNECTION=@@COLLATION_CONNECTION */;
/*!40101 SET NAMES utf8mb4 */;

--
-- قاعدة بيانات: `gym_database`
--

DELIMITER $$
--
-- الإجراءات
--
CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_member_checkin` (IN `p_member_id` INT, IN `p_branch_id` INT, IN `p_entry_method` ENUM('QR Code','RFID Card','Fingerprint','Manual'))   BEGIN
    DECLARE v_member_name VARCHAR(120) DEFAULT NULL;
    DECLARE v_member_gender ENUM('Male', 'Female') DEFAULT NULL;
    DECLARE v_branch_name VARCHAR(100) DEFAULT NULL;
    DECLARE v_branch_type ENUM('Men', 'Ladies') DEFAULT NULL;

    DECLARE v_sub_id INT DEFAULT NULL;
    DECLARE v_sub_status ENUM('Active', 'Frozen', 'Expired', 'Cancelled') DEFAULT NULL;
    DECLARE v_start_date DATE DEFAULT NULL;
    DECLARE v_end_date DATE DEFAULT NULL;

    DECLARE v_active_freeze_count INT DEFAULT 0;
    DECLARE v_open_checkin_count INT DEFAULT 0;

    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    SELECT full_name, gender
    INTO v_member_name, v_member_gender
    FROM members
    WHERE member_id = p_member_id;

    IF v_member_gender IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: رقم العضو غير موجود في النظام.';
    END IF;

    SELECT branch_name, branch_type
    INTO v_branch_name, v_branch_type
    FROM branches
    WHERE branch_id = p_branch_id;

    IF v_branch_type IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: رقم الفرع غير موجود في النظام.';
    END IF;

    IF (v_member_gender = 'Male' AND v_branch_type != 'Men')
       OR (v_member_gender = 'Female' AND v_branch_type != 'Ladies') THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: نوع الفرع لا يتطابق مع عضوية هذا المشترك.';
    END IF;

    SELECT COUNT(*)
    INTO v_open_checkin_count
    FROM member_checkins
    WHERE member_id = p_member_id
      AND checkout_time IS NULL;

    IF v_open_checkin_count > 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: العضو لديه تسجيل دخول مفتوح حالياً ولم يسجل خروجاً بعد.';
    END IF;

    SELECT subscription_id, status, start_date, end_date
    INTO v_sub_id, v_sub_status, v_start_date, v_end_date
    FROM subscriptions
    WHERE member_id = p_member_id
    ORDER BY end_date DESC, subscription_id DESC
    LIMIT 1;

    IF v_sub_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: لا يوجد اشتراك مسجل لهذا العضو.';
    END IF;

    IF v_sub_status = 'Frozen' THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: اشتراك العضو مجمد حالياً.';
    END IF;

    IF v_sub_status != 'Active' OR CURDATE() > v_end_date THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: اشتراك العضو منتهٍ أو ملغى.';
    END IF;

    IF CURDATE() < v_start_date THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: لم يحن تاريخ بداية الاشتراك بعد.';
    END IF;

    SELECT COUNT(*)
    INTO v_active_freeze_count
    FROM subscription_freezes
    WHERE subscription_id = v_sub_id
      AND request_status = 'Approved'
      AND CURDATE() BETWEEN start_date AND end_date;

    IF v_active_freeze_count > 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'فشل الدخول: الاشتراك ضمن فترة تجميد معتمدة حالياً.';
    END IF;

    INSERT INTO member_checkins (member_id, branch_id, entry_method)
    VALUES (p_member_id, p_branch_id, p_entry_method);

    SELECT
        LAST_INSERT_ID() AS checkin_id,
        v_member_name AS member_name,
        v_branch_name AS branch_name,
        NOW() AS checkin_time,
        'تم تسجيل الدخول بنجاح' AS message;
END$$

CREATE DEFINER=`root`@`localhost` PROCEDURE `sp_member_checkout` (IN `p_member_id` INT)   BEGIN
    UPDATE member_checkins
    SET checkout_time = NOW()
    WHERE member_id = p_member_id
      AND checkout_time IS NULL
    ORDER BY checkin_time DESC
    LIMIT 1;

    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'لا يوجد تسجيل دخول مفتوح لهذا العضو.';
    END IF;

    SELECT
        p_member_id AS member_id,
        NOW() AS checkout_time,
        'تم تسجيل الخروج بنجاح' AS message;
END$$

DELIMITER ;

-- --------------------------------------------------------

--
-- بنية الجدول `classes`
--

CREATE TABLE `classes` (
  `class_id` int(11) NOT NULL,
  `class_name` varchar(100) NOT NULL,
  `trainer_id` int(11) DEFAULT NULL,
  `branch_id` int(11) DEFAULT NULL,
  `schedule_time` datetime NOT NULL,
  `max_capacity` int(11) DEFAULT 20
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- إرجاع أو استيراد بيانات الجدول `classes`
--

INSERT INTO `classes` (`class_id`, `class_name`, `trainer_id`, `branch_id`, `schedule_time`, `max_capacity`) VALUES
(1, 'حصة لياقة عالية الكثافة HIIT', 3, 1, '2026-12-06 18:00:00', 25),
(2, 'تدريب سباحة متقدم', 6, 2, '2026-12-07 19:30:00', 15),
(3, 'كروس فت وتحدي التحمّل', 3, 1, '2026-12-07 18:00:00', 20),
(4, 'ورشة التغذية الرياضية وحساب السعرات', 4, 2, '2026-12-07 19:00:00', 30),
(5, 'ملاكمة للمبتدئين ولياقة قتالية', 5, 1, '2026-12-08 18:30:00', 18),
(6, 'تمارين الإطالة والوقاية من الإصابات', 6, 2, '2026-12-08 17:30:00', 15),
(7, 'بيلاتس وتقوية العضلات العميقة', 7, 3, '2026-12-09 17:00:00', 16),
(8, 'سبينينج وحرق السعرات', 8, 3, '2026-12-09 19:00:00', 24);

-- --------------------------------------------------------

--
-- بنية الجدول `class_bookings`
--

CREATE TABLE `class_bookings` (
  `booking_id` int(11) NOT NULL,
  `class_id` int(11) NOT NULL,
  `member_id` int(11) NOT NULL,
  `booked_at` timestamp NULL DEFAULT current_timestamp(),
  `attendance_status` enum('Booked','Attended','Missed','Cancelled') DEFAULT 'Booked'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- إرجاع أو استيراد بيانات الجدول `class_bookings`
--

INSERT INTO `class_bookings` (`booking_id`, `class_id`, `member_id`, `booked_at`, `attendance_status`) VALUES
(1, 1, 1, '2026-12-04 17:57:48', 'Booked'),
(2, 2, 2, '2026-12-04 17:57:48', 'Booked'),
(3, 1, 4, '2026-12-04 18:16:02', 'Booked'),
(4, 3, 4, '2026-12-04 18:16:02', 'Booked'),
(5, 3, 5, '2026-12-04 18:16:02', 'Booked'),
(6, 5, 5, '2026-12-04 18:16:02', 'Cancelled'),
(7, 4, 7, '2026-12-04 18:16:02', 'Booked'),
(8, 6, 7, '2026-12-04 18:16:02', 'Booked'),
(9, 7, 9, '2026-12-04 18:16:02', 'Booked'),
(10, 8, 10, '2026-12-04 18:16:02', 'Booked');

-- --------------------------------------------------------

--
-- بنية الجدول `members`
--

CREATE TABLE `members` (
  `member_id` int(11) NOT NULL,
  `full_name` varchar(120) NOT NULL,
  `email` varchar(120) NOT NULL,
  `phone` varchar(20) NOT NULL,
  `date_of_birth` date DEFAULT NULL,
  `gender` enum('Male','Female') NOT NULL,
  `home_branch_id` int(11) DEFAULT NULL,
  `registered_at` timestamp NULL DEFAULT current_timestamp()
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- إرجاع أو استيراد بيانات الجدول `members`
--

INSERT INTO `members` (`member_id`, `full_name`, `email`, `phone`, `date_of_birth`, `gender`, `home_branch_id`, `registered_at`) VALUES
(1, 'خالد العتيبي', 'khaled.demo@example.com', '0500000001', '1998-04-12', 'Male', 1, '2026-12-04 17:57:48'),
(2, 'سعود الحربي', 'saud.demo@example.com', '0500000002', '2001-09-23', 'Male', 2, '2026-12-04 17:57:48'),
(3, 'سارة الغامدي', 'sara.demo@example.com', '0500000003', '1996-11-05', 'Female', 3, '2026-12-04 17:57:48'),
(4, 'فيصل المطيري', 'faisal.demo@example.com', '0500000004', '1995-03-18', 'Male', 1, '2026-12-04 18:14:01'),
(5, 'بندر العنزي', 'bandar.demo@example.com', '0500000005', '1999-07-22', 'Male', 1, '2026-12-04 18:14:01'),
(6, 'يزن الجهني', 'yazan.demo@example.com', '0500000006', '2002-01-14', 'Male', 1, '2026-12-04 18:14:01'),
(7, 'نايف الشمري', 'naif.demo@example.com', '0500000007', '1993-12-03', 'Male', 2, '2026-12-04 18:14:01'),
(8, 'طلال السليم', 'talal.demo@example.com', '0500000008', '1997-08-29', 'Male', 2, '2026-12-04 18:14:01'),
(9, 'منى القحطاني', 'mona.demo@example.com', '0500000009', '1994-05-10', 'Female', 3, '2026-12-04 18:14:01'),
(10, 'شهد العمري', 'shahad.demo@example.com', '0500000010', '2000-10-19', 'Female', 3, '2026-12-04 18:14:01');

-- --------------------------------------------------------

--
-- بنية الجدول `membership_plans`
--

CREATE TABLE `membership_plans` (
  `plan_id` int(11) NOT NULL,
  `plan_name` varchar(100) NOT NULL,
  `tier` enum('Basic','Plus','Pro') NOT NULL,
  `duration_months` int(11) NOT NULL,
  `price` decimal(10,2) NOT NULL,
  `freeze_days_allowed` int(11) DEFAULT 0
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- إرجاع أو استيراد بيانات الجدول `membership_plans`
--

INSERT INTO `membership_plans` (`plan_id`, `plan_name`, `tier`, `duration_months`, `price`, `freeze_days_allowed`) VALUES
(1, 'باقة 3 أشهر أساسية', 'Basic', 3, 1450.00, 15),
(2, 'باقة 6 أشهر بلس', 'Plus', 6, 2600.00, 30),
(3, 'باقة سنوية برو', 'Pro', 12, 4800.00, 60);

-- --------------------------------------------------------

--
-- بنية الجدول `member_checkins`
--

CREATE TABLE `member_checkins` (
  `checkin_id` int(11) NOT NULL,
  `member_id` int(11) NOT NULL,
  `branch_id` int(11) NOT NULL,
  `checkin_time` datetime NOT NULL DEFAULT current_timestamp(),
  `checkout_time` datetime DEFAULT NULL,
  `entry_method` enum('QR Code','RFID Card','Fingerprint','Manual') DEFAULT 'QR Code'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- إرجاع أو استيراد بيانات الجدول `member_checkins`
--

INSERT INTO `member_checkins` (`checkin_id`, `member_id`, `branch_id`, `checkin_time`, `checkout_time`, `entry_method`) VALUES
(1, 1, 1, '2026-12-03 17:30:00', '2026-12-03 19:00:00', 'QR Code'),
(2, 1, 1, '2026-12-04 18:15:00', NULL, 'QR Code'),
(3, 2, 2, '2026-12-04 16:00:00', '2026-12-04 17:20:00', 'Fingerprint');

-- --------------------------------------------------------

--
-- بنية الجدول `personal_training_sessions`
--

CREATE TABLE `personal_training_sessions` (
  `session_id` int(11) NOT NULL,
  `member_id` int(11) NOT NULL,
  `trainer_id` int(11) NOT NULL,
  `branch_id` int(11) NOT NULL,
  `session_datetime` datetime NOT NULL,
  `duration_minutes` int(11) NOT NULL DEFAULT 60,
  `session_fee` decimal(10,2) NOT NULL,
  `session_status` enum('Scheduled','Completed','Cancelled','No-Show') DEFAULT 'Scheduled',
  `notes` varchar(255) DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- إرجاع أو استيراد بيانات الجدول `personal_training_sessions`
--

INSERT INTO `personal_training_sessions` (`session_id`, `member_id`, `trainer_id`, `branch_id`, `session_datetime`, `duration_minutes`, `session_fee`, `session_status`, `notes`) VALUES
(1, 1, 3, 1, '2026-12-08 17:00:00', 60, 260.00, 'Scheduled', 'بناء برنامج قوة وظيفية أسبوعي'),
(2, 2, 4, 2, '2026-12-08 20:00:00', 45, 180.00, 'Scheduled', 'قياس InBody وإعداد نظام غذائي للتنشيف'),
(3, 1, 5, 1, '2026-12-09 19:30:00', 60, 280.00, 'Scheduled', 'تدريب خاص على أساسيات الملاكمة والحركة'),
(4, 2, 6, 2, '2026-12-09 18:00:00', 60, 300.00, 'Scheduled', 'جلسة تأهيل لمرونة مفصل الكتف'),
(5, 9, 7, 3, '2026-12-10 17:30:00', 60, 240.00, 'Scheduled', 'تقييم التوازن والمرونة وبناء جدول بيلاتس'),
(6, 10, 8, 3, '2026-12-10 19:00:00', 45, 210.00, 'Scheduled', 'جلسة كارديو فردية لرفع اللياقة القلبية');

-- --------------------------------------------------------

--
-- بنية الجدول `trainers`
--

CREATE TABLE `trainers` (
  `trainer_id` int(11) NOT NULL,
  `full_name` varchar(120) NOT NULL,
  `specialty` varchar(100) NOT NULL,
  `branch_id` int(11) DEFAULT NULL,
  `hire_date` date DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

--
-- إرجاع أو استيراد بيانات الجدول `trainers`
--

INSERT INTO `trainers` (`trainer_id`, `full_name`, `specialty`, `branch_id`, `hire_date`) VALUES
(3, 'ماجد القحطاني', 'مدرب كروس فت ولياقة وظيفية', 1, '2024-05-01'),
(4, 'عبدالله الزهراني', 'أخصائي تغذية رياضية وقياسات جسم', 2, '2024-06-15'),
(5, 'راشد السبيعي', 'مدرب ملاكمة وفنون قتالية', 1, '2025-01-10'),
(6, 'وليد الغامدي', 'أخصائي إعادة تأهيل وإصابات رياضية', 2, '2025-03-20'),
(7, 'نورة المالكي', 'مدربة بيلاتس ويوجا ومرونة', 3, '2024-09-01'),
(8, 'ريم الحربي', 'مدربة لياقة جماعية وسبينينج', 3, '2025-02-12');

--
-- Indexes for dumped tables
--

--
-- فهارس للجدول `classes`
--
ALTER TABLE `classes`
  ADD PRIMARY KEY (`class_id`),
  ADD KEY `trainer_id` (`trainer_id`);

--
-- فهارس للجدول `class_bookings`
--
ALTER TABLE `class_bookings`
  ADD PRIMARY KEY (`booking_id`),
  ADD UNIQUE KEY `class_id` (`class_id`,`member_id`),
  ADD KEY `member_id` (`member_id`);

--
-- فهارس للجدول `members`
--
ALTER TABLE `members`
  ADD PRIMARY KEY (`member_id`),
  ADD UNIQUE KEY `email` (`email`);

--
-- فهارس للجدول `membership_plans`
--
ALTER TABLE `membership_plans`
  ADD PRIMARY KEY (`plan_id`);

--
-- فهارس للجدول `member_checkins`
--
ALTER TABLE `member_checkins`
  ADD PRIMARY KEY (`checkin_id`),
  ADD KEY `idx_checkin_member_time` (`member_id`,`checkin_time`);

--
-- فهارس للجدول `personal_training_sessions`
--
ALTER TABLE `personal_training_sessions`
  ADD PRIMARY KEY (`session_id`),
  ADD UNIQUE KEY `uq_trainer_slot` (`trainer_id`,`session_datetime`),
  ADD KEY `member_id` (`member_id`);

--
-- فهارس للجدول `trainers`
--
ALTER TABLE `trainers`
  ADD PRIMARY KEY (`trainer_id`);

--
-- AUTO_INCREMENT for dumped tables
--

--
-- AUTO_INCREMENT for table `classes`
--
ALTER TABLE `classes`
  MODIFY `class_id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=9;

--
-- AUTO_INCREMENT for table `class_bookings`
--
ALTER TABLE `class_bookings`
  MODIFY `booking_id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=11;

--
-- AUTO_INCREMENT for table `members`
--
ALTER TABLE `members`
  MODIFY `member_id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=11;

--
-- AUTO_INCREMENT for table `membership_plans`
--
ALTER TABLE `membership_plans`
  MODIFY `plan_id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT for table `member_checkins`
--
ALTER TABLE `member_checkins`
  MODIFY `checkin_id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=4;

--
-- AUTO_INCREMENT for table `personal_training_sessions`
--
ALTER TABLE `personal_training_sessions`
  MODIFY `session_id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=7;

--
-- AUTO_INCREMENT for table `trainers`
--
ALTER TABLE `trainers`
  MODIFY `trainer_id` int(11) NOT NULL AUTO_INCREMENT, AUTO_INCREMENT=9;

--
-- القيود المفروضة على الجداول الملقاة
--

--
-- قيود الجداول `classes`
--
ALTER TABLE `classes`
  ADD CONSTRAINT `classes_ibfk_1` FOREIGN KEY (`trainer_id`) REFERENCES `trainers` (`trainer_id`) ON DELETE SET NULL,
  ADD CONSTRAINT `classes_ibfk_2` FOREIGN KEY (`branch_id`) REFERENCES `branches` (`branch_id`) ON DELETE CASCADE;

--
-- قيود الجداول `class_bookings`
--
ALTER TABLE `class_bookings`
  ADD CONSTRAINT `class_bookings_ibfk_1` FOREIGN KEY (`class_id`) REFERENCES `classes` (`class_id`) ON DELETE CASCADE,
  ADD CONSTRAINT `class_bookings_ibfk_2` FOREIGN KEY (`member_id`) REFERENCES `members` (`member_id`) ON DELETE CASCADE;

--
-- قيود الجداول `members`
--
ALTER TABLE `members`
  ADD CONSTRAINT `members_ibfk_1` FOREIGN KEY (`home_branch_id`) REFERENCES `branches` (`branch_id`) ON DELETE SET NULL;

--
-- قيود الجداول `member_checkins`
--
ALTER TABLE `member_checkins`
  ADD CONSTRAINT `member_checkins_ibfk_1` FOREIGN KEY (`member_id`) REFERENCES `members` (`member_id`) ON DELETE CASCADE,
  ADD CONSTRAINT `member_checkins_ibfk_2` FOREIGN KEY (`branch_id`) REFERENCES `branches` (`branch_id`);

--
-- قيود الجداول `personal_training_sessions`
--
ALTER TABLE `personal_training_sessions`
  ADD CONSTRAINT `personal_training_sessions_ibfk_1` FOREIGN KEY (`member_id`) REFERENCES `members` (`member_id`) ON DELETE CASCADE,
  ADD CONSTRAINT `personal_training_sessions_ibfk_2` FOREIGN KEY (`trainer_id`) REFERENCES `trainers` (`trainer_id`),
  ADD CONSTRAINT `personal_training_sessions_ibfk_3` FOREIGN KEY (`branch_id`) REFERENCES `branches` (`branch_id`);

--
-- قيود الجداول `trainers`
--
ALTER TABLE `trainers`
  ADD CONSTRAINT `trainers_ibfk_1` FOREIGN KEY (`branch_id`) REFERENCES `branches` (`branch_id`) ON DELETE SET NULL;
COMMIT;

/*!40101 SET CHARACTER_SET_CLIENT=@OLD_CHARACTER_SET_CLIENT */;
/*!40101 SET CHARACTER_SET_RESULTS=@OLD_CHARACTER_SET_RESULTS */;
/*!40101 SET COLLATION_CONNECTION=@OLD_COLLATION_CONNECTION */;
